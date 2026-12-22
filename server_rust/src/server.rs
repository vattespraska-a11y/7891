//! Multi-threaded TCP server wrapping the single-threaded authoritative 20Hz WorldState.
//! Each client has dedicated reader/writer threads connected via std::sync::mpsc channels,
//! guaranteeing zero locks inside the 20Hz simulation loop.

use std::collections::HashMap;
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Receiver, Sender};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

use crate::persistence::PersistenceStore;
use crate::protocol::{decode_client_body, encode_server, read_frame, write_frame, ClientMsg};
use crate::world::{Outbox, WorldState, TICK_MS};

enum NetEvent {
    Connected { conn_id: u64, tx: Sender<Arc<Vec<u8>>> },
    Message { conn_id: u64, msg: ClientMsg },
    Disconnected { conn_id: u64 },
}

pub struct RunningServer {
    pub local_addr: SocketAddr,
    stop: Arc<AtomicBool>,
    sim_thread: Option<thread::JoinHandle<()>>,
}

impl RunningServer {
    pub fn start(bind_addr: &str, save_dir: PathBuf) -> Result<Self, String> {
        let listener = TcpListener::bind(bind_addr).map_err(|e| format!("bind {bind_addr} failed: {e}"))?;
        let local_addr = listener.local_addr().map_err(|e| format!("local_addr failed: {e}"))?;
        listener.set_nonblocking(true).map_err(|e| format!("set_nonblocking failed: {e}"))?;

        let stop = Arc::new(AtomicBool::new(false));
        let (ev_tx, ev_rx) = mpsc::channel::<NetEvent>();

        // Acceptor thread
        let accept_stop = Arc::clone(&stop);
        let accept_tx = ev_tx.clone();
        thread::spawn(move || {
            let mut next_conn_id = 1u64;
            while !accept_stop.load(Ordering::Relaxed) {
                match listener.accept() {
                    Ok((stream, _peer)) => {
                        let conn_id = next_conn_id;
                        next_conn_id += 1;
                        spawn_client_io(conn_id, stream, accept_tx.clone(), Arc::clone(&accept_stop));
                    }
                    Err(ref e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        thread::sleep(Duration::from_millis(5));
                    }
                    Err(_) => {
                        thread::sleep(Duration::from_millis(10));
                    }
                }
            }
        });

        // Authoritative 20 Hz simulation loop thread
        let sim_stop = Arc::clone(&stop);
        let sim_thread = thread::spawn(move || {
            run_simulation_loop(save_dir, ev_rx, sim_stop);
        });

        Ok(Self {
            local_addr,
            stop,
            sim_thread: Some(sim_thread),
        })
    }

    pub fn shutdown(mut self) {
        self.stop.store(true, Ordering::Relaxed);
        if let Some(h) = self.sim_thread.take() {
            let _ = h.join();
        }
    }
}

fn spawn_client_io(
    conn_id: u64,
    stream: TcpStream,
    ev_tx: Sender<NetEvent>,
    stop: Arc<AtomicBool>,
) {
    let _ = stream.set_nodelay(true);
    let _ = stream.set_nonblocking(false);
    let _ = stream.set_read_timeout(Some(Duration::from_millis(200)));
    let Ok(mut write_stream) = stream.try_clone() else { return };
    let mut read_stream = stream;

    let (out_tx, out_rx) = mpsc::channel::<Arc<Vec<u8>>>();
    if ev_tx.send(NetEvent::Connected { conn_id, tx: out_tx }).is_err() {
        return;
    }

    // Writer thread
    let w_stop = Arc::clone(&stop);
    thread::spawn(move || {
        while !w_stop.load(Ordering::Relaxed) {
            match out_rx.recv_timeout(Duration::from_millis(200)) {
                Ok(frame) => {
                    if write_frame(&mut write_stream, &frame).is_err() {
                        break;
                    }
                }
                Err(mpsc::RecvTimeoutError::Timeout) => {}
                Err(mpsc::RecvTimeoutError::Disconnected) => break,
            }
        }
    });

    // Reader thread
    thread::spawn(move || {
        while !stop.load(Ordering::Relaxed) {
            match read_frame(&mut read_stream) {
                Ok(body) => {
                    if let Ok(msg) = decode_client_body(&body) {
                        if ev_tx.send(NetEvent::Message { conn_id, msg }).is_err() {
                            break;
                        }
                    }
                }
                Err(ref e)
                    if e.kind() == std::io::ErrorKind::WouldBlock
                        || e.kind() == std::io::ErrorKind::TimedOut =>
                {
                    continue;
                }
                Err(_) => break,
            }
        }
        let _ = ev_tx.send(NetEvent::Disconnected { conn_id });
    });
}

fn run_simulation_loop(save_dir: PathBuf, ev_rx: Receiver<NetEvent>, stop: Arc<AtomicBool>) {
    let mut world = WorldState::new(PersistenceStore::new(save_dir));
    let mut clients: HashMap<u64, Sender<Arc<Vec<u8>>>> = HashMap::new();
    let mut outbox: Outbox = Vec::with_capacity(256);
    let tick_dur = Duration::from_millis(TICK_MS);
    let mut next_tick = Instant::now();
    let mut snap_frame_cache: HashMap<usize, Arc<Vec<u8>>> = HashMap::new();

    while !stop.load(Ordering::Relaxed) {
        // Drain all pending client inputs
        while let Ok(ev) = ev_rx.try_recv() {
            match ev {
                NetEvent::Connected { conn_id, tx } => {
                    clients.insert(conn_id, tx);
                }
                NetEvent::Message { conn_id, msg } => {
                    world.handle_client_msg(conn_id, msg, &mut outbox);
                }
                NetEvent::Disconnected { conn_id } => {
                    clients.remove(&conn_id);
                    world.handle_disconnect(conn_id, &mut outbox);
                }
            }
        }

        let now = Instant::now();
        if now >= next_tick {
            world.step_tick(&mut outbox);
            next_tick += tick_dur;
            if next_tick < now {
                next_tick = now + tick_dur;
            }
        }

        // Flush encoded frames (shared cell snapshots encoded ONCE per unique Arc pointer!)
        if !outbox.is_empty() {
            snap_frame_cache.clear();
            for (conn_id, msg) in outbox.drain(..) {
                if let Some(tx) = clients.get(&conn_id) {
                    let frame = match &msg {
                        crate::protocol::ServerMsg::WorldSnapshot { entities, .. } => {
                            let ptr_key = Arc::as_ptr(entities) as usize;
                            snap_frame_cache
                                .entry(ptr_key)
                                .or_insert_with(|| Arc::new(encode_server(&msg)))
                                .clone()
                        }
                        _ => Arc::new(encode_server(&msg)),
                    };
                    let _ = tx.send(frame);
                }
            }
        }

        thread::sleep(Duration::from_millis(2));
    }

    // Persist every connected player cleanly on graceful shutdown
    for p in world.players.values() {
        let _ = world.store.save_atomic(&p.to_save());
    }
}
