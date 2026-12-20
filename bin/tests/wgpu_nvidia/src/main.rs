// From this directory: cargo build && ../../sb ./target/debug/wgpu_nvidia
use std::{error::Error, sync::mpsc};
use wgpu::util::{BufferInitDescriptor, DeviceExt, DownloadBuffer};

fn main() -> Result<(), Box<dyn Error>> {
    let instance = wgpu::Instance::new(&wgpu::InstanceDescriptor {
        backends: wgpu::Backends::VULKAN,
        ..Default::default()
    });
    let adapter = instance
        .enumerate_adapters(wgpu::Backends::VULKAN)
        .into_iter()
        .find(|adapter| {
            let info = adapter.get_info();
            println!(
                "Vulkan: {} ({:?}, {})",
                info.name, info.device_type, info.driver
            );
            info.vendor == 0x10de && info.device_type != wgpu::DeviceType::Cpu
        })
        .ok_or("No NVIDIA Vulkan GPU found. Check /dev/nvidia* and the NVIDIA Vulkan driver.")?;
    let (device, queue) = pollster::block_on(adapter.request_device(&Default::default()))?;

    let shader = device.create_shader_module(wgpu::ShaderModuleDescriptor {
        label: None,
        source: wgpu::ShaderSource::Wgsl(
            "@group(0) @binding(0) var<storage, read_write> value: u32;
             @compute @workgroup_size(1) fn main() { value *= 2u; }"
                .into(),
        ),
    });
    let pipeline = device.create_compute_pipeline(&wgpu::ComputePipelineDescriptor {
        label: None,
        layout: None,
        module: &shader,
        entry_point: Some("main"),
        compilation_options: Default::default(),
        cache: None,
    });
    let buffer = device.create_buffer_init(&BufferInitDescriptor {
        label: None,
        contents: &21u32.to_le_bytes(),
        usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC,
    });
    let bindings = device.create_bind_group(&wgpu::BindGroupDescriptor {
        label: None,
        layout: &pipeline.get_bind_group_layout(0),
        entries: &[wgpu::BindGroupEntry {
            binding: 0,
            resource: buffer.as_entire_binding(),
        }],
    });
    let mut encoder = device.create_command_encoder(&Default::default());
    {
        let mut pass = encoder.begin_compute_pass(&Default::default());
        pass.set_pipeline(&pipeline);
        pass.set_bind_group(0, &bindings, &[]);
        pass.dispatch_workgroups(1, 1, 1);
    }
    queue.submit([encoder.finish()]);

    let (tx, rx) = mpsc::channel();
    DownloadBuffer::read_buffer(&device, &queue, &buffer.slice(..), move |result| {
        tx.send(result).unwrap();
    });
    device.poll(wgpu::PollType::Wait)?;
    let data = rx.recv()??;
    let value = u32::from_le_bytes(data[..].try_into()?);
    if value != 42 {
        return Err(format!("GPU returned {value}, expected 42").into());
    }
    println!(
        "PASS: {} computed 21 × 2 = {value}",
        adapter.get_info().name
    );
    Ok(())
}
