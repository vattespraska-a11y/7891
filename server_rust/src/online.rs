//! Godot guest village. WebSocket framing and JSON are handled by Tungstenite and Serde.
use shanhe_mmo_server::{protocol::{ClientMsg, ServerMsg}, world::{Outbox, WorldState, TICK_MS}};
use std::{collections::HashMap, io, net::{TcpListener, TcpStream}, sync::mpsc, thread, time::{Duration, Instant}};
use tungstenite::{accept_with_config, protocol::WebSocketConfig, Error, Message, WebSocket};

#[derive(serde::Deserialize)]
#[serde(tag = "op", deny_unknown_fields)]
enum Request {
    Enter { name: String },
    Move { x: f32, y: f32, z: f32, yaw: f32, flags: u8 },
    AttackReq {},
    Chat { channel: u8, text: String },
    Party { action: u8, party: u32 },
}

impl Request {
    fn into_message(self, id: u64, joined: bool) -> Option<ClientMsg> {
        match self {
            Self::Enter { name } if !joined && !name.trim().is_empty() && !name.chars().any(char::is_control) =>
                Some(ClientMsg::LoginReq { account: format!("guest_{id}"), display_name: name, appearance_id: 0 }),
            Self::Move { x, y, z, yaw, flags } if joined => Some(ClientMsg::MoveInput {
                seq: 0, x, y: y.clamp(0.0, 2.0), z, yaw_deg: yaw, state_flags: flags & 1,
            }),
            // Guest combat derives the swing from the last accepted movement.
            Self::AttackReq {} if joined => Some(ClientMsg::AttackReq {
                combo_step: 1, dir_x: 0.0, dir_z: 0.0,
            }),
            Self::Chat { channel, text } if joined && matches!(channel, 0 | 2) && !text.chars().any(char::is_control) =>
                Some(ClientMsg::ChatSend { channel, text }),
            Self::Party { action, party } if joined && action <= 2 =>
                Some(ClientMsg::PartyReq { action, party_id: party }),
            _ => None,
        }
    }
}

struct Peer {
    socket: WebSocket<TcpStream>,
    last_input: Instant,
    last_chat: Option<Instant>,
}

impl Peer {
    fn receive(&mut self, id: u64, world: &mut WorldState, out: &mut Outbox) -> bool {
        if self.last_input.elapsed() > Duration::from_secs(15) { return false; }
        for _ in 0..8 {
            let msg = match self.socket.read() {
                Ok(Message::Text(t)) => t,
                Ok(Message::Ping(_) | Message::Pong(_)) => continue,
                Err(Error::Io(e)) if e.kind() == io::ErrorKind::WouldBlock => break,
                _ => return false,
            };
            let Ok(req) = serde_json::from_str::<Request>(&msg) else { return false };
            let joined = world.conn_to_entity.contains_key(&id);
            let Some(input) = req.into_message(id, joined) else { return false };
            if matches!(input, ClientMsg::ChatSend { .. }) {
                if self.last_chat.is_some_and(|t| t.elapsed() < Duration::from_millis(300)) {
                    out.push((id, ServerMsg::SystemNotice { kind: 0, text: "发言太快，请稍候".into() }));
                    continue;
                }
                self.last_chat = Some(Instant::now());
            }
            self.last_input = Instant::now();
            world.handle_client_msg(id, input, out);
        }
        true
    }
}

fn main() -> io::Result<()> {
    let address = std::env::var("SHANHE_WS_BIND").unwrap_or_else(|_| "localhost:7892".into());
    let listener = TcpListener::bind(address)?;
    println!("SHANHE_ONLINE {} | 青溪村 · 游客服 · 20 Hz", listener.local_addr()?);
    // Handshakes never block the simulation. Bound both pending and active connections.
    let (tx, rx) = mpsc::sync_channel(16);
    thread::spawn(move || {
        for result in listener.incoming() {
            let Ok(stream) = result else { break };
            let timeout = Some(Duration::from_secs(3));
            if stream.set_read_timeout(timeout).is_err() || stream.set_write_timeout(timeout).is_err() { continue; }
            let config = WebSocketConfig::default().max_message_size(Some(2048))
                .max_frame_size(Some(2048)).write_buffer_size(0).max_write_buffer_size(256 * 1024);
            if let Ok(socket) = accept_with_config(stream, Some(config)) {
                if socket.get_ref().set_nonblocking(true).is_ok() && socket.get_ref().set_nodelay(true).is_ok() {
                    if tx.send(socket).is_err() { break; }
                }
            }
        }
    });
    let mut world = WorldState::guest_village();
    let mut clients = HashMap::<u64, Peer>::new();
    let mut sequence = 0;
    let mut out = Outbox::new();
    let mut next = Instant::now();
    loop {
        for socket in rx.try_iter().take(16) {
            if clients.len() >= 64 { continue; }
            sequence += 1;
            clients.insert(sequence, Peer { socket, last_input: Instant::now(), last_chat: None });
        }
        clients.retain(|&id, peer| {
            if peer.receive(id, &mut world, &mut out) { return true; }
            world.handle_disconnect(id, &mut out);
            false
        });
        if Instant::now() >= next {
            world.step_tick(&mut out);
            next += Duration::from_millis(TICK_MS);
            if next < Instant::now() { next = Instant::now() + Duration::from_millis(TICK_MS); }
        }
        let mut failed = Vec::new();
        for (id, message) in out.drain(..) {
            let Some(peer) = clients.get_mut(&id) else { continue };
            let json = serde_json::to_string(&message)?;
            match peer.socket.send(Message::text(json)) {
                Ok(()) => (),
                Err(Error::Io(e)) if e.kind() == io::ErrorKind::WouldBlock => (),
                Err(_) => failed.push(id),
            }
        }
        for id in failed {
            clients.remove(&id);
            world.handle_disconnect(id, &mut out);
        }
        thread::sleep(Duration::from_millis(4));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn guests_cannot_select_accounts_or_access_tcp_only_actions() {
        assert!(serde_json::from_str::<Request>(r#"{"op":"Enter","name":"甲","account":"other"}"#).is_err());
        assert!(serde_json::from_str::<Request>(r#"{"op":"AttackReq","damage":500}"#).is_err());
        assert!(Request::AttackReq {}.into_message(1, false).is_none());
        assert!(matches!(serde_json::from_str::<Request>(r#"{"op":"AttackReq"}"#)
            .unwrap().into_message(1, true), Some(ClientMsg::AttackReq { combo_step: 1, .. })));
        assert!(Request::Party { action: 0, party: 0 }.into_message(1, false).is_none());
        assert!(Request::Enter { name: "甲".into() }.into_message(1, true).is_none());
    }

    fn two_guests() -> WorldState {
        let mut world = WorldState::guest_village();
        assert_eq!(world.mobs.len(), 1);
        for id in 1..=2 {
            let login = Request::Enter { name: format!("guest{id}") }.into_message(id, false).unwrap();
            world.handle_client_msg(id, login, &mut vec![]);
        }
        world
    }

    fn swing(world: &mut WorldState, id: u64, out: &mut Outbox) {
        world.handle_client_msg(id, Request::AttackReq {}.into_message(id, true).unwrap(), out);
    }

    #[test]
    fn guest_melee_checks_facing_distance_and_individual_cooldown() {
        let mut world = two_guests();
        let mut out = vec![];
        let target = *world.mobs.keys().next().unwrap();
        let max_hp = world.mobs[&target].max_hp;
        let move_to = |z, yaw| ClientMsg::MoveInput {
            seq: 0, x: -30.6, y: 0.0, z, yaw_deg: yaw, state_flags: 0,
        };
        world.handle_client_msg(1, move_to(43.0, 180.0), &mut out);
        swing(&mut world, 1, &mut out);
        assert_eq!(world.mobs[&target].hp, max_hp);
        for _ in 0..8 { world.step_tick(&mut out); }
        world.handle_client_msg(1, move_to(46.0, 0.0), &mut out);
        swing(&mut world, 1, &mut out);
        assert_eq!(world.mobs[&target].hp, max_hp);
        for _ in 0..8 { world.step_tick(&mut out); }
        world.handle_client_msg(1, move_to(43.0, 0.0), &mut out);
        swing(&mut world, 1, &mut out);
        let after = world.mobs[&target].hp;
        assert!(after < max_hp);
        swing(&mut world, 1, &mut out);
        assert_eq!(world.mobs[&target].hp, after);
        swing(&mut world, 2, &mut out);
        assert!(world.mobs[&target].hp < after);
    }

    #[test]
    fn simultaneous_finish_once_respawn_no_loot_or_guest_saves() {
        use shanhe_mmo_server::persistence::PersistenceStore;
        let mut world = two_guests();
        let root = std::env::temp_dir().join(format!("shanhe_practice_{}", std::process::id()));
        world.store = PersistenceStore::new(&root);
        let target = *world.mobs.keys().next().unwrap();
        world.mobs.get_mut(&target).unwrap().hp = 1;
        let mut out = vec![];
        for id in 1..=2 { swing(&mut world, id, &mut out); }
        for id in 1..=2 {
            assert_eq!(out.iter().filter(|(to, msg)| *to == id && matches!(msg,
                ServerMsg::CombatEvent { target_hp_after: 0, .. })).count(), 1);
        }
        assert!(world.aoi.cell_of(target).is_none());
        for _ in 1..(10_000 / TICK_MS) { world.step_tick(&mut out); }
        assert_eq!(world.mobs[&target].hp, 0);
        world.step_tick(&mut out);
        assert_eq!(world.mobs[&target].hp, world.mobs[&target].max_hp);
        assert!(world.aoi.cell_of(target).is_some());
        for id in 1..=2 {
            world.handle_client_msg(id, ClientMsg::ZoneTransfer { zone_id: 1 }, &mut out);
            let p = &world.players[&world.conn_to_entity[&id]];
            assert_eq!((p.zone_id, p.cultivation, p.gold, p.kills, p.hp), (0, 0, 50, 0, 120));
            world.handle_disconnect(id, &mut out);
        }
        assert_eq!(std::fs::read_dir(&root).unwrap().count(), 0);
        std::fs::remove_dir(root).unwrap();
    }
}
