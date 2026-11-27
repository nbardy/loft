use super::*;
pub(super) use loft_wgpu::interop::*;
use loft_wgpu::ray_query;
impl Runner {
    pub fn bind_external_buffer(&mut self, inst: InstanceId, table: TableId, buf: Arc<wgpu::Buffer>) -> Result<()> {
        let limits = self.device.limits();
        let i = self.instance(inst)?;
        let t = i.tables.get_mut(&table).ok_or(RunnerError::UnknownResource)?;
        if !matches!(t.resource, Resource::Buffer(_)) { return Err(RunnerError::AbiMismatch); }
        let logical = logical_size(&t.decl);
        let mut required = buffer_usage(&i.decl, table);
        if !matches!(t.decl.lifetime, TableLifetime::DynamicArena { .. }) && !i.decl.resources.resets.contains(&table)
            && !i.decl.state.as_ref().is_some_and(|s| s.table == table) {
            required.remove(wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::COPY_SRC);
        }
        check_buffer(buf.size(), buf.usage(), logical, required)?;
        i.compute.check_buffer(table, buf.size(), buf.usage(), logical, &limits)?;
        let epoch = next_epoch(i.resource_epoch)?;
        t.resource = Resource::Buffer(Some(buf));
        if t.decl.lifetime == TableLifetime::External { t.active = t.decl.capacity; }
        t.epoch = epoch;
        i.resource_epoch = epoch;
        Ok(())
    }

    /// Adopt or replace a TLAS created on this runner's device. Load the bundle with
    /// [Self::load_bundle] and bind the TLAS before preparing or encoding a frame.
    pub fn bind_external_tlas(&mut self, inst: InstanceId, table: TableId, tlas: wgpu::Tlas) -> Result<()> {
        let i = self.instance(inst)?;
        let t = i.tables.get_mut(&table).ok_or(RunnerError::UnknownResource)?;
        if t.decl.lifetime != TableLifetime::External
            || !matches!(t.resource, Resource::VacantAccelerationStructure | Resource::AccelerationStructure(_))
        {
            return Err(RunnerError::AbiMismatch);
        }
        let epoch = next_epoch(i.resource_epoch)?;
        t.resource = Resource::AccelerationStructure(tlas);
        t.epoch = epoch;
        i.resource_epoch = epoch;
        Ok(())
    }

    /// Rebuild the bound TLAS in the caller's encoder before recording its first consumer.
    /// The existing bind groups retain the same TLAS handle.
    pub fn update_external_tlas(
        &mut self,
        inst: InstanceId,
        table: TableId,
        encoder: &mut wgpu::CommandEncoder,
        instances: &[ray_query::TlasInstanceDesc<'_>],
    ) -> Result<()> {
        let device = self.device.clone();
        let t = self.instance(inst)?.tables.get_mut(&table).ok_or(RunnerError::UnknownResource)?;
        if t.decl.lifetime != TableLifetime::External {
            return Err(RunnerError::AbiMismatch);
        }
        let Resource::AccelerationStructure(tlas) = &mut t.resource else {
            return Err(RunnerError::UnknownResource);
        };
        ray_query::update_tlas(&device, encoder, tlas, instances)
    }

    pub fn declare_external_texture(&mut self, inst: InstanceId, table: TableId, desc: &wgpu::TextureDescriptor<'_>) -> Result<()> {
        let features = self.device.features();
        let i = self.instance(inst)?;
        let t = i.tables.get_mut(&table).ok_or(RunnerError::UnknownResource)?;
        if t.decl.lifetime != TableLifetime::External { return Err(RunnerError::AbiMismatch); }
        let TextureContract(shape, usage) = desc.into();
        check_texture(i.compute.resource_bindings(table),shape,usage,features)?;
        t.resource.declare(desc)
    }
    pub fn allocate_texture(&mut self, inst: InstanceId, table: TableId, desc: &wgpu::TextureDescriptor<'_>) -> Result<()> {
        let d = self.device.clone();
        let i = self.instance(inst)?;
        let t = i.tables.get_mut(&table).ok_or(RunnerError::UnknownResource)?;
        if t.decl.lifetime == TableLifetime::External || !matches!(t.resource,Resource::Texture(TextureBinding::Vacant)) {
            return Err(RunnerError::AbiMismatch);
        }
        let contract = TextureContract::from(desc);
        check_texture(i.compute.resource_bindings(table),contract.0,contract.1,d.features())?;
        let epoch = next_epoch(i.resource_epoch)?;
        t.resource = Resource::Texture(TextureBinding::Bound(contract, Arc::new(d.create_texture(desc))));
        t.epoch = epoch;
        i.resource_epoch = epoch;
        Ok(())
    }
    pub fn bind_external_texture(&mut self, inst: InstanceId, table: TableId, tex: Arc<wgpu::Texture>) -> Result<()> {
        let i = self.instance(inst)?;
        let t = i.tables.get_mut(&table).ok_or(RunnerError::UnknownResource)?;
        let epoch = next_epoch(i.resource_epoch)?;
        t.resource.adopt(tex)?;
        t.epoch = epoch;
        i.resource_epoch = epoch;
        Ok(())
    }
    pub fn export_buffer(&self, inst: InstanceId, table: TableId) -> Option<Arc<wgpu::Buffer>> {
        self.instances.get(inst.0 as usize)?.tables.get(&table)?.buffer().cloned()
    }
    pub fn export_texture(&self, inst: InstanceId, table: TableId) -> Option<Arc<wgpu::Texture>> {
        self.instances.get(inst.0 as usize)?.tables.get(&table)?.texture()
    }
}
