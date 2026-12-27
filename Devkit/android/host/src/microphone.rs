use cpal::{
    BufferSize, Sample, SampleFormat, SampleRate, Stream, StreamConfig,
    traits::{DeviceTrait, HostTrait, StreamTrait},
};
use safer_ffi::{prelude::*, slice};
use std::{
    collections::{BTreeMap, VecDeque},
    sync::{Arc, Mutex, MutexGuard, PoisonError, mpsc},
    thread,
};

const UNAVAILABLE: i32 = 2;
const RATE: u32 = 48_000;

type Changed = extern "C" fn(u32);

#[derive(Default)]
struct Samples {
    bytes: VecDeque<u8>,
    lost: bool,
}

struct Recording {
    samples: Arc<Mutex<Samples>>,
    stop: mpsc::Sender<()>,
}

static OPEN: Mutex<BTreeMap<u32, Arc<Recording>>> = Mutex::new(BTreeMap::new());

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

fn append<T: Sample>(samples: &Mutex<Samples>, data: &[T], id: u32, changed: Changed)
where
    i16: cpal::FromSample<T>,
{
    lock(samples).bytes.extend(data.iter().flat_map(|sample| i16::from_sample(*sample).to_le_bytes()));
    changed(id);
}

fn start(id: u32, samples: Arc<Mutex<Samples>>, changed: Changed) -> Option<Stream> {
    let device = cpal::default_host().default_input_device()?;
    let format = device.default_input_config().ok()?.sample_format();
    let config = StreamConfig { channels: 1, sample_rate: SampleRate(RATE), buffer_size: BufferSize::Default };
    let failed = {
        let samples = samples.clone();
        move |_| {
            lock(&samples).lost = true;
            changed(id);
        }
    };
    let stream = match format {
        SampleFormat::F32 => device.build_input_stream(&config, move |data: &[f32], _| append(&samples, data, id, changed), failed, None),
        _ => device.build_input_stream(&config, move |data: &[i16], _| append(&samples, data, id, changed), failed, None),
    };
    let stream = stream.ok()?;
    stream.play().ok()?;
    Some(stream)
}

#[ffi_export]
pub fn loom_android_microphone_open(id: u32, changed: Changed) -> i32 {
    let (stop, stopped) = mpsc::channel();
    let (ready, started) = mpsc::channel();
    let samples = Arc::new(Mutex::new(Samples::default()));
    let recording = Arc::new(Recording { samples: samples.clone(), stop });
    thread::spawn(move || {
        let stream = start(id, samples, changed);
        let _ = ready.send(stream.is_some());
        if let Some(stream) = stream {
            let _ = stopped.recv();
            drop(stream);
        }
    });
    if started.recv().unwrap_or(false) {
        lock(&OPEN).insert(id, recording);
        0
    } else {
        UNAVAILABLE
    }
}

#[ffi_export]
pub fn loom_android_microphone_read(id: u32, mut out: slice::Mut<'_, u8>) -> isize {
    let Some(recording) = lock(&OPEN).get(&id).cloned() else { return 0 };
    let mut samples = lock(&recording.samples);
    let count = out.len().min(samples.bytes.len());
    out.iter_mut().zip(samples.bytes.drain(..count)).for_each(|(to, from)| *to = from);
    if count == 0 && samples.lost { -1 } else { count as isize }
}

#[ffi_export]
pub fn loom_android_microphone_close(id: u32) {
    if let Some(recording) = lock(&OPEN).remove(&id) {
        let _ = recording.stop.send(());
    }
}
