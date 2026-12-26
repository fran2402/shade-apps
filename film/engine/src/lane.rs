//! Threads that draw. A lane has one waiting job per picture: a newer one takes the place of the one
//! that hasn't started, and one that has started is finished, so that scrubbing shows every frame it
//! can and never none.

use std::panic::{AssertUnwindSafe, catch_unwind};
use std::sync::{Arc, Condvar, Mutex};
use std::thread::JoinHandle;

type Work = Box<dyn FnOnce() + Send>;

#[derive(Default)]
struct Queue {
    jobs: Vec<(String, Work)>,
    closed: bool,
}

pub struct Lane {
    queue: Arc<(Mutex<Queue>, Condvar)>,
    threads: Vec<JoinHandle<()>>,
}

impl Lane {
    /// `background`: media reads give way to those of the monitors.
    pub fn new(name: &str, threads: usize, background: bool) -> Lane {
        let queue: Arc<(Mutex<Queue>, Condvar)> = Arc::default();
        let threads = (0..threads)
            .filter_map(|n| {
                let q = queue.clone();
                std::thread::Builder::new().name(format!("{name}-{n}")).stack_size(16 << 20).spawn(move || filmcraft_media::cancel::with_background(background, || run(&q))).ok()
            })
            .collect();
        Lane { queue, threads }
    }

    pub fn submit(&self, key: &str, work: impl FnOnce() + Send + 'static) {
        let (m, cv) = &*self.queue;
        let mut q = m.lock().unwrap_or_else(|e| e.into_inner());
        match q.jobs.iter_mut().find(|(k, _)| k == key) {
            Some(j) => j.1 = Box::new(work),
            None => q.jobs.push((key.to_string(), Box::new(work))),
        }
        cv.notify_one();
    }

    pub fn forget(&self, key: &str) {
        self.queue.0.lock().unwrap_or_else(|e| e.into_inner()).jobs.retain(|(k, _)| k != key);
    }
}

fn run(q: &(Mutex<Queue>, Condvar)) {
    loop {
        let work = {
            let mut g = q.0.lock().unwrap_or_else(|e| e.into_inner());
            loop {
                if g.closed {
                    return;
                }
                if !g.jobs.is_empty() {
                    break g.jobs.remove(0).1;
                }
                g = q.1.wait(g).unwrap_or_else(|e| e.into_inner());
            }
        };
        // one picture that can't be drawn is no reason to stop drawing
        let _ = catch_unwind(AssertUnwindSafe(work));
    }
}

impl Drop for Lane {
    fn drop(&mut self) {
        {
            let mut q = self.queue.0.lock().unwrap_or_else(|e| e.into_inner());
            q.closed = true;
            q.jobs.clear();
        }
        self.queue.1.notify_all();
        for t in self.threads.drain(..) {
            let _ = t.join();
        }
    }
}
