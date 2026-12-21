use loft_native::validate_ticks;

#[test]
fn replay_coverage_rejects_missing_required_samples() {
    let ticks = [0, 0, 87664305607208, 87664305668541, 87664306238625, 87664306309833];
    assert_eq!(validate_ticks(&ticks, &[false, true, true]).unwrap(), (ticks[2], ticks[5]));
    assert!(validate_ticks(&ticks, &[true, true, true]).is_err() && validate_ticks(&[0; 6], &[false, true, true]).is_err());
    assert!(validate_ticks(&ticks, &[false; 3]).is_err() && validate_ticks(&ticks, &[true; 5]).is_err());
    for i in 2..6 { let mut m = ticks; m[i] = 0; assert!(validate_ticks(&m, &[false, true, true]).is_err()); }
    let overlap = [93352607917125, 93352607926250, 93352607949250, 93352608450041, 93352608077416, 93352608085291, 93352608450458, 93352608477750, 93352608491250, 93352609391083];
    assert_eq!(validate_ticks(&overlap, &[true; 5]).unwrap(), (overlap[0], overlap[9]));
}
