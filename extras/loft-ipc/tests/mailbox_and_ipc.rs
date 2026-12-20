use loft_ipc::{
    ElemFormatTag, ExportHandle, FLAG_CAM_CUT, FLAG_DISOCCLUSION_VALID, HEADER_BYTES,
    InteropTier, L2M_SLOTS, M2L_SLOTS, MAILBOX_MAGIC, MailboxHeader, MailboxStateMachine,
    NO_SLOT, SLOT_ALIGN, ShmBacking, SlotMetadata, align_for_metal_no_copy, align_slot_stride,
    compute_decay_weight, native_gpu, pack_state, slot_meta_offset, slot_payload_offset,
    total_region_bytes, unpack_state,
};

#[test]
fn mailbox_header_abi_and_alignment() {
    assert_eq!(std::mem::size_of::<MailboxHeader>(), HEADER_BYTES);
    assert_eq!(std::mem::align_of::<MailboxHeader>(), 64);
    assert_eq!(align_slot_stride(1).unwrap(), SLOT_ALIGN);
    assert_eq!(align_slot_stride(SLOT_ALIGN).unwrap(), SLOT_ALIGN);
    assert_eq!(align_slot_stride(SLOT_ALIGN + 1).unwrap(), 2 * SLOT_ALIGN);
    assert!(align_slot_stride(0).is_err());
    assert_eq!(slot_meta_offset(0), 256);
    assert_eq!(slot_meta_offset(1), 512);
    assert_eq!(slot_meta_offset(2), 768);
    assert_eq!(slot_payload_offset(0, SLOT_ALIGN).unwrap(), SLOT_ALIGN);
    assert_eq!(slot_payload_offset(2, 2 * SLOT_ALIGN).unwrap(), 5 * SLOT_ALIGN);
    assert_eq!(total_region_bytes(L2M_SLOTS, SLOT_ALIGN).unwrap(), 4 * SLOT_ALIGN);
    assert_eq!(total_region_bytes(M2L_SLOTS, SLOT_ALIGN).unwrap(), 3 * SLOT_ALIGN);
    assert_eq!(align_for_metal_no_copy(1), Some(SLOT_ALIGN));
    assert_eq!(align_for_metal_no_copy(0), None);

    for (epoch, pinned, ready) in [
        (0u64, NO_SLOT, NO_SLOT),
        (1, 0, 2),
        (42, 2, 1),
        ((1u64 << 60) - 1, 1, 0),
    ] {
        let packed = pack_state(epoch, pinned, ready);
        assert_eq!(packed, (epoch << 4) | (u64::from(pinned) << 2) | u64::from(ready));
        assert_eq!(unpack_state(packed), (epoch, pinned, ready));
    }

    let meta = SlotMetadata {
        source_epoch: 17,
        frame_time_s: 3.25,
        sim_tick: 390,
        ttl_ms: 500,
        flags: FLAG_CAM_CUT | FLAG_DISOCCLUSION_VALID,
        payload_len: 1024,
        view_proj: std::array::from_fn(|i| i as f32 + 0.5),
        inv_view_proj: std::array::from_fn(|i| -(i as f32) - 0.25),
        width: 512,
        height: 512,
        channels: 3,
        elem_format: ElemFormatTag::Rgb8.as_u32(),
        table_id: 7,
        active_rows: 128,
    };
    let mut bytes = [0u8; HEADER_BYTES];
    meta.write_to_header_bytes(&mut bytes, 3, SLOT_ALIGN as u32, pack_state(17, 1, 2), 0, 9);
    assert_eq!(u32::from_le_bytes(bytes[0..4].try_into().unwrap()), MAILBOX_MAGIC);
    let roundtrip = SlotMetadata::read_from_header_bytes(&bytes).unwrap();
    assert_eq!(roundtrip, meta);

    let header = MailboxHeader::new(L2M_SLOTS as u32, SLOT_ALIGN as u32, meta);
    assert!(header.validate(total_region_bytes(L2M_SLOTS, SLOT_ALIGN).unwrap()).is_ok());
    assert!(header.validate(SLOT_ALIGN).is_err());
    let mut bad_slots = MailboxHeader::new(4, SLOT_ALIGN as u32, meta);
    assert!(bad_slots.validate(total_region_bytes(4, SLOT_ALIGN).unwrap()).is_err());
    bad_slots.slot_count = 0;
    assert!(bad_slots.validate(total_region_bytes(L2M_SLOTS, SLOT_ALIGN).unwrap()).is_err());

    assert!((compute_decay_weight(0.0, 500) - 1.0).abs() < 1e-6);
    assert!((compute_decay_weight(0.25, 500) - 1.0).abs() < 1e-6);
    assert!((compute_decay_weight(0.375, 500) - 0.5).abs() < 1e-6);
    assert!(compute_decay_weight(0.5, 500).abs() < 1e-6);
    assert!(compute_decay_weight(2.0, 500).abs() < 1e-6);
    assert!(compute_decay_weight(0.0, 0).abs() < 1e-6);
}

#[test]
fn l2m_three_slot_latest_wins_and_pin_protection() {
    let mb = MailboxStateMachine::l2m();
    assert_eq!(mb.state(), (0, NO_SLOT, NO_SLOT));
    assert_eq!(mb.try_pin_latest(0), None);

    // Publish 3 frames before consumer wakes: slot 0 -> 1 -> 2; 2 unread frames overwritten.
    let s0 = mb.try_begin_write().unwrap();
    assert_eq!(mb.publish(s0), 1);
    let s1 = mb.try_begin_write().unwrap();
    assert_ne!(s1, s0);
    assert_eq!(mb.publish(s1), 2);
    let s2 = mb.try_begin_write().unwrap();
    assert_ne!(s2, s1);
    assert_eq!(mb.publish(s2), 3);
    assert_eq!(mb.dropped(), 2);

    // Consumer pins latest (slot 2, epoch 3).
    let (pinned, ep) = mb.try_pin_latest(0).unwrap();
    assert_eq!((pinned, ep), (s2, 3));
    assert_eq!(mb.try_pin_latest(3), None);

    // Producer publishes 40 frames while consumer keeps `pinned` locked: must NEVER touch `pinned`.
    for i in 0..40u64 {
        let w = mb.try_begin_write().unwrap();
        assert_ne!(w, pinned, "producer overwrote pinned slot on iteration {i}");
        let published_ep = mb.publish(w);
        assert_eq!(published_ep, 4 + i);
    }

    // Release pin and confirm consumer jumps straight to epoch 43.
    mb.unpin(pinned);
    let (next_slot, next_ep) = mb.try_pin_latest(3).unwrap();
    assert_eq!(next_ep, 43);
    mb.unpin(next_slot);
}

#[test]
fn m2l_two_slot_ping_pong_state_machine() {
    let mb = MailboxStateMachine::m2l();
    let s0 = mb.try_begin_write().unwrap();
    assert_eq!(s0, 0);
    assert_eq!(mb.publish(s0), 1);

    // Loft pins slot 0.
    let (p0, e0) = mb.try_pin_latest(0).unwrap();
    assert_eq!((p0, e0), (0, 1));

    // ML writes back slot 1 and publishes epoch 2 without touching pinned slot 0.
    let s1 = mb.try_begin_write().unwrap();
    assert_eq!(s1, 1);
    assert_eq!(mb.publish(s1), 2);

    // Now slot 0 is pinned and slot 1 is unread ready: ML must stall cleanly (None), no corruption.
    assert_eq!(mb.try_begin_write(), None);

    // Loft swaps to slot 1 (atomically unpinning slot 0).
    let (p1, e1) = mb.try_pin_latest(e0).unwrap();
    assert_eq!((p1, e1), (1, 2));

    // Slot 0 is immediately reusable.
    let s2 = mb.try_begin_write().unwrap();
    assert_eq!(s2, 0);
    assert_eq!(mb.publish(s2), 3);
    mb.unpin(p1);
    assert_eq!(mb.dropped(), 0);
}

#[test]
fn export_handle_and_native_gpu_gates() {
    let handle = ExportHandle::PosixShm {
        backing: ShmBacking::PosixName("/loft_test".into()),
        total_bytes: 4 * SLOT_ALIGN,
        slot_count: 3,
        slot_stride: SLOT_ALIGN,
        page_aligned_16k: true,
    };
    assert_eq!(handle.kind_tag(), 1);
    assert_eq!(handle.tier(), InteropTier::Tier2AsyncShm);
    assert!(!handle.is_zero_copy());

    assert!(native_gpu::validate_metal_no_copy_region(SLOT_ALIGN, 2 * SLOT_ALIGN).is_ok());
    assert!(native_gpu::validate_metal_no_copy_region(SLOT_ALIGN + 64, SLOT_ALIGN).is_err());
    assert!(native_gpu::validate_metal_no_copy_region(SLOT_ALIGN, 1024).is_err());
    assert_eq!(
        native_gpu::is_metal_hal_enabled(),
        cfg!(all(target_os = "macos", feature = "metal-hal"))
    );
    assert_eq!(
        native_gpu::is_vulkan_hal_enabled(),
        cfg!(all(target_os = "linux", feature = "vulkan-hal"))
    );
}

#[cfg(unix)]
mod unix_tests {
    use loft_ipc::{
        AckPayload, ControlClient, ControlOpcode, ControlServer, DoorbellPayload, ElemFormatTag,
        FLAG_RGB8, HEADER_BYTES, MAILBOX_MAGIC, ShmConfig, ShmRegion, SlotMetadata, StepPayload,
        uds::{decode_params, read_frame, write_frame},
    };
    use std::{
        fs::OpenOptions,
        io::{ErrorKind, Write},
        path::PathBuf,
        sync::{
            Arc,
            atomic::{AtomicU64, Ordering},
        },
        thread,
        time::Duration,
    };

    fn unique_temp(tag: &str, ext: &str) -> PathBuf {
        static NEXT: AtomicU64 = AtomicU64::new(0);
        let n = NEXT.fetch_add(1, Ordering::Relaxed);
        std::env::temp_dir().join(format!("loft_ipc_{}_{}_{}.{ext}", std::process::id(), tag, n))
    }

    #[test]
    fn shm_file_backed_round_trip_and_stress() {
        let path = unique_temp("l2m", "shm");
        let _ = std::fs::remove_file(&path);
        let cfg = ShmConfig {
            slot_count: 3,
            payload_bytes: 256,
            elem_format: ElemFormatTag::Rgb8.as_u32(),
            width: 8,
            height: 8,
            channels: 4,
            table_id: 5,
        };
        let producer = Arc::new(ShmRegion::create_file(&path, cfg).unwrap());
        let consumer = Arc::new(ShmRegion::open_file(&path).unwrap());

        assert_eq!(producer.slot_count(), 3);
        assert_eq!(consumer.slot_stride(), 16 * 1024);
        assert_eq!(producer.total_bytes(), consumer.total_bytes());

        let meta = SlotMetadata {
            source_epoch: 1,
            frame_time_s: 1.5,
            sim_tick: 90,
            ttl_ms: 250,
            flags: FLAG_RGB8,
            payload_len: 256,
            width: 8,
            height: 8,
            channels: 4,
            elem_format: ElemFormatTag::Rgb8.as_u32(),
            table_id: 5,
            active_rows: 8,
            ..SlotMetadata::default()
        };
        let ep = producer.write_latest(&[0xA5u8; 256], &meta).unwrap().unwrap();
        assert_eq!(ep, 1);

        let seen = consumer
            .consume_latest_with(0, |slot, epoch, got_meta, bytes| {
                assert!(slot < 3);
                assert_eq!(epoch, 1);
                assert_eq!(got_meta.sim_tick, 90);
                assert_eq!(got_meta.flags, FLAG_RGB8);
                assert_eq!(bytes.len(), 256);
                assert!(bytes.iter().all(|&b| b == 0xA5));
                epoch
            })
            .unwrap()
            .unwrap();
        assert_eq!(seen, 1);

        // Concurrent producer/consumer tear-free stress across 500 frames.
        let p = Arc::clone(&producer);
        let c = Arc::clone(&consumer);
        let writer = thread::spawn(move || {
            for seq in 1u64..=500 {
                let tag = (seq & 0xFF) as u8;
                let payload = [tag; 256];
                let m = SlotMetadata {
                    source_epoch: seq,
                    sim_tick: seq,
                    payload_len: 256,
                    ..SlotMetadata::default()
                };
                assert!(p.write_latest(&payload, &m).unwrap().is_some());
            }
        });
        let mut last_ep = 1u64;
        let mut observed = 0u64;
        while last_ep < 501 {
            if let Some(guard) = c.try_pin_latest(last_ep).unwrap() {
                let expected = (guard.meta().sim_tick & 0xFF) as u8;
                assert!(guard.as_bytes().iter().all(|&b| b == expected), "torn slot payload detected");
                last_ep = guard.epoch();
                observed += 1;
                if observed.is_multiple_of(5) {
                    thread::yield_now();
                }
            } else {
                thread::yield_now();
            }
        }
        writer.join().unwrap();
        assert!(observed >= 1);
    }

    #[test]
    fn shm_rejects_truncated_and_bad_magic_files() {
        let bad_path = unique_temp("corrupt", "shm");
        {
            let mut f = OpenOptions::new()
                .create(true)
                .truncate(true)
                .write(true)
                .open(&bad_path)
                .unwrap();
            let mut page = vec![0u8; 16 * 1024];
            page[0..4].copy_from_slice(&0xDEAD_BEEFu32.to_le_bytes());
            f.write_all(&page).unwrap();
        }
        assert!(ShmRegion::open_file(&bad_path).is_err());

        // Valid magic, bad version, truncated size.
        {
            let mut f = OpenOptions::new()
                .create(true)
                .truncate(true)
                .write(true)
                .open(&bad_path)
                .unwrap();
            let mut page = vec![0u8; 16 * 1024];
            page[0..4].copy_from_slice(&MAILBOX_MAGIC.to_le_bytes());
            page[4..8].copy_from_slice(&1u32.to_le_bytes());
            page[48..52].copy_from_slice(&3u32.to_le_bytes());
            page[52..56].copy_from_slice(&(16 * 1024u32).to_le_bytes());
            page[60..64].copy_from_slice(&(HEADER_BYTES as u32).to_le_bytes());
            f.write_all(&page).unwrap();
        }
        assert!(ShmRegion::open_file(&bad_path).is_err());
        let _ = std::fs::remove_file(&bad_path);
    }

    #[test]
    fn shm_posix_named_round_trip() {
        let name = format!("/loft_t_{}", std::process::id() % 1_000_000);
        let producer = match ShmRegion::create_posix(&name, ShmConfig::m2l(128)) {
            Ok(region) => region,
            Err(loft_ipc::IpcError::Io(err)) if err.kind() == ErrorKind::PermissionDenied => {
                eprintln!("skipping POSIX shm_open test (sandbox EPERM)");
                return;
            }
            Err(err) => panic!("unexpected shm_open error: {err}"),
        };
        let consumer = ShmRegion::open_posix(&name).unwrap();
        let meta = SlotMetadata { payload_len: 128, sim_tick: 7, ..SlotMetadata::default() };
        producer.write_latest(&[0x5Au8; 128], &meta).unwrap().unwrap();
        let got = consumer.try_pin_latest(0).unwrap().unwrap();
        // Concurrent readers on the same `&ShmRegion` must fail cleanly with `Busy` (no UB / pin stealing).
        assert!(matches!(consumer.try_pin_latest(0), Err(loft_ipc::IpcError::Busy)));
        assert!(matches!(consumer.ready_meta(), Err(loft_ipc::IpcError::Busy)));
        assert_eq!(got.meta().sim_tick, 7);
        assert!(got.as_bytes().iter().all(|&b| b == 0x5A));
        drop(got);
        assert_eq!(consumer.ready_meta().unwrap().unwrap().sim_tick, 7);
        assert!(matches!(
            ShmRegion::create_file(unique_temp("oversize", "shm"), ShmConfig::l2m(u32::MAX as usize + 1)),
            Err(loft_ipc::IpcError::Capacity(_))
        ));
        drop(consumer);
        drop(producer);
    }

    #[test]
    fn uds_control_doorbell_round_trip() {
        let sock_path = unique_temp("uds", "sock");
        let server = ControlServer::bind_replacing(&sock_path).unwrap();
        let handle = thread::spawn(move || {
            let mut stream = server.accept().unwrap();
            stream.set_read_timeout(Some(Duration::from_secs(5))).unwrap();

            let ping = read_frame(&mut stream).unwrap();
            assert_eq!(ping.opcode, ControlOpcode::Ping);
            write_frame(&mut stream, &loft_ipc::ControlFrame::empty(ControlOpcode::Pong, ping.seq)).unwrap();

            let db_frame = read_frame(&mut stream).unwrap();
            assert_eq!(db_frame.opcode, ControlOpcode::Doorbell);
            let db = DoorbellPayload::decode(&db_frame.payload).unwrap();
            assert_eq!(db, DoorbellPayload { epoch: 42, table_id: 3, active_rows: 100 });
            let ack = AckPayload { epoch: db.epoch, status: 0, dropped: 1 };
            write_frame(
                &mut stream,
                &loft_ipc::ControlFrame::with_payload(ControlOpcode::Ack, db_frame.seq, ack.encode().to_vec()),
            )
            .unwrap();

            let param_frame = read_frame(&mut stream).unwrap();
            assert_eq!(param_frame.opcode, ControlOpcode::SetParam);
            let params = decode_params(&param_frame.payload).unwrap();
            assert_eq!(params.len(), 2);
            assert_eq!(params[0].0, 1);
            assert!((params[0].1 - 0.75).abs() < 1e-6);

            let step_frame = read_frame(&mut stream).unwrap();
            assert_eq!(step_frame.opcode, ControlOpcode::StepRequest);
            let step = StepPayload::decode(&step_frame.payload).unwrap();
            assert_eq!(step.steps, 4);
            assert!((step.frame_time_s - 2.5).abs() < 1e-9);

            let bye = read_frame(&mut stream).unwrap();
            assert_eq!(bye.opcode, ControlOpcode::Shutdown);
        });

        let mut client = ControlClient::connect(&sock_path).unwrap();
        client.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
        assert_eq!(client.ping(11).unwrap(), 11);
        client.doorbell(DoorbellPayload { epoch: 42, table_id: 3, active_rows: 100 }, 12).unwrap();
        let (ack, seq) = client.wait_ack().unwrap();
        assert_eq!(seq, 12);
        assert_eq!(ack, AckPayload { epoch: 42, status: 0, dropped: 1 });
        client.set_params(&[(1, 0.75), (4, 12.0)], 13).unwrap();
        client.step(StepPayload { frame_time_s: 2.5, steps: 4, flags: 0 }, 14).unwrap();
        client.shutdown(15).unwrap();

        handle.join().unwrap();
        assert!(!sock_path.exists());
    }
}
