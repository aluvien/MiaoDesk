use super::{audio_thread, MediaSender};
use std::sync::{
    atomic::{AtomicU8, Ordering},
    Arc,
};

/// The decoder and output stream can be replaced while the session stays open.
#[derive(Clone)]
pub(crate) struct PlaybackVolume(Arc<AtomicU8>);

impl Default for PlaybackVolume {
    fn default() -> Self {
        Self(Arc::new(AtomicU8::new(100)))
    }
}

impl PlaybackVolume {
    pub(crate) fn set(&self, value: &str) {
        if let Ok(percent @ 0..=100) = value.parse::<u8>() {
            self.0.store(percent, Ordering::Relaxed);
        }
    }

    pub(crate) fn get(&self) -> u8 {
        self.0.load(Ordering::Relaxed)
    }

    pub(super) fn start(self) -> MediaSender {
        audio_thread(move |handler, frame| handler.handle_frame_at_volume(frame, self.get()))
    }
}
