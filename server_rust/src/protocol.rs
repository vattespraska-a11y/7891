//! Exact Little-Endian binary wire protocol shared 1:1 with UE 5.9 C++ `ShanheNetProtocol.h`.
//! Frame format: `[u32 body_len_le][u16 opcode_le][payload...]`, where `body_len = 2 + payload.len()`.

use std::io::{self, Read, Write};
use std::sync::Arc;

pub const MAX_FRAME_BYTES: usize = 65_536;
pub const MAX_STR_BYTES: usize = 256;

// Client -> Server opcodes
pub const OP_LOGIN_REQ: u16 = 0x0001;
pub const OP_MOVE_INPUT: u16 = 0x0002;
pub const OP_ATTACK_REQ: u16 = 0x0003;
pub const OP_SKILL_REQ: u16 = 0x0004;
pub const OP_CHAT_SEND: u16 = 0x0005;
pub const OP_ZONE_TRANSFER: u16 = 0x0006;
pub const OP_PARTY_REQ: u16 = 0x0007;
pub const OP_PING: u16 = 0x0008;

// Server -> Client opcodes
pub const OP_LOGIN_ACK: u16 = 0x0101;
pub const OP_WORLD_SNAPSHOT: u16 = 0x0102;
pub const OP_COMBAT_EVENT: u16 = 0x0103;
pub const OP_BOSS_TELEGRAPH: u16 = 0x0104;
pub const OP_CHAT_BROADCAST: u16 = 0x0105;
pub const OP_SYSTEM_NOTICE: u16 = 0x0106;
pub const OP_PLAYER_STATS: u16 = 0x0107;
pub const OP_PONG: u16 = 0x0108;

#[derive(Debug, Clone, PartialEq)]
pub enum ClientMsg {
    LoginReq {
        account: String,
        display_name: String,
        appearance_id: u8,
    },
    MoveInput {
        seq: u32,
        x: f32,
        y: f32,
        z: f32,
        yaw_deg: f32,
        state_flags: u8,
    },
    AttackReq {
        combo_step: u8,
        dir_x: f32,
        dir_z: f32,
    },
    SkillReq {
        skill_id: u8,
        dir_x: f32,
        dir_z: f32,
    },
    ChatSend {
        channel: u8,
        text: String,
    },
    ZoneTransfer {
        zone_id: u8,
    },
    PartyReq {
        action: u8,
        party_id: u32,
    },
    Ping {
        client_time_ms: u64,
    },
}

#[derive(Debug, Clone, PartialEq)]
#[cfg_attr(feature = "online", derive(serde::Serialize))]
pub struct SnapshotEntity {
    pub entity_id: u64,
    pub kind: u8, // 0=player, 1=monster, 2=world_boss
    pub appearance_id: u8,
    pub x: f32,
    pub y: f32,
    pub z: f32,
    pub yaw_deg: f32,
    pub hp: i32,
    pub max_hp: i32,
    pub qi: i32,
    pub max_qi: i32,
    pub level: u16,
    pub state_flags: u8,
    pub party_id: u32,
    pub name: Arc<str>,
}

#[derive(Debug, Clone, PartialEq)]
#[cfg_attr(feature = "online", derive(serde::Serialize), serde(tag = "op"))]
pub enum ServerMsg {
    LoginAck {
        ok: bool,
        entity_id: u64,
        zone_id: u8,
        server_tick: u64,
        hp: i32,
        max_hp: i32,
        qi: i32,
        max_qi: i32,
        level: u16,
        cultivation: u32,
        gold: u32,
        x: f32,
        y: f32,
        z: f32,
        msg: String,
    },
    WorldSnapshot {
        server_tick: u64,
        zone_id: u8,
        online_total: u16,
        entities: Arc<Vec<SnapshotEntity>>,
    },
    CombatEvent {
        attacker_id: u64,
        target_id: u64,
        skill_id: u8,
        amount: i32,
        is_crit: bool,
        is_dodged: bool,
        target_hp_after: i32,
        target_max_hp: i32,
    },
    BossTelegraph {
        boss_id: u64,
        shape: u8, // 0=circle, 1=cone
        x: f32,
        z: f32,
        radius: f32,
        yaw_deg: f32,
        cast_ms: u16,
    },
    ChatBroadcast {
        channel: u8,
        sender_id: u64,
        sender_name: String,
        text: String,
    },
    SystemNotice {
        kind: u8,
        text: String,
    },
    PlayerStats {
        entity_id: u64,
        hp: i32,
        max_hp: i32,
        qi: i32,
        max_qi: i32,
        level: u16,
        cultivation: u32,
        gold: u32,
        party_id: u32,
        zone_id: u8,
    },
    Pong {
        client_time_ms: u64,
        server_tick: u64,
    },
}

pub struct BinWriter {
    buf: Vec<u8>,
}

impl BinWriter {
    pub fn new(opcode: u16) -> Self {
        Self::with_capacity(opcode, 64)
    }
    pub fn with_capacity(opcode: u16, cap: usize) -> Self {
        let mut buf = Vec::with_capacity(cap);
        buf.extend_from_slice(&0u32.to_le_bytes());
        buf.extend_from_slice(&opcode.to_le_bytes());
        Self { buf }
    }
    pub fn u8(&mut self, v: u8) { self.buf.push(v); }
    pub fn u16(&mut self, v: u16) { self.buf.extend_from_slice(&v.to_le_bytes()); }
    pub fn u32(&mut self, v: u32) { self.buf.extend_from_slice(&v.to_le_bytes()); }
    pub fn i32(&mut self, v: i32) { self.buf.extend_from_slice(&v.to_le_bytes()); }
    pub fn u64(&mut self, v: u64) { self.buf.extend_from_slice(&v.to_le_bytes()); }
    pub fn f32(&mut self, v: f32) {
        let clean = if v.is_finite() { v } else { 0.0 };
        self.buf.extend_from_slice(&clean.to_le_bytes());
    }
    pub fn str(&mut self, s: &str) {
        let bytes = s.as_bytes();
        let take = bytes.len().min(MAX_STR_BYTES);
        let mut valid_len = take;
        while valid_len > 0 && !s.is_char_boundary(valid_len) {
            valid_len -= 1;
        }
        self.u16(valid_len as u16);
        self.buf.extend_from_slice(&bytes[..valid_len]);
    }
    pub fn finish(mut self) -> Vec<u8> {
        let body_len = (self.buf.len() - 4) as u32;
        self.buf[0..4].copy_from_slice(&body_len.to_le_bytes());
        self.buf
    }
}

pub struct BinReader<'a> {
    data: &'a [u8],
    pos: usize,
}

impl<'a> BinReader<'a> {
    pub fn new(data: &'a [u8]) -> Self { Self { data, pos: 0 } }
    fn take(&mut self, n: usize) -> Result<&'a [u8], String> {
        if self.pos + n > self.data.len() {
            return Err("unexpected EOF".into());
        }
        let s = &self.data[self.pos..self.pos + n];
        self.pos += n;
        Ok(s)
    }
    pub fn u8(&mut self) -> Result<u8, String> { Ok(self.take(1)?[0]) }
    pub fn u16(&mut self) -> Result<u16, String> {
        let b = self.take(2)?;
        Ok(u16::from_le_bytes([b[0], b[1]]))
    }
    pub fn u32(&mut self) -> Result<u32, String> {
        let b = self.take(4)?;
        Ok(u32::from_le_bytes([b[0], b[1], b[2], b[3]]))
    }
    pub fn i32(&mut self) -> Result<i32, String> {
        let b = self.take(4)?;
        Ok(i32::from_le_bytes([b[0], b[1], b[2], b[3]]))
    }
    pub fn u64(&mut self) -> Result<u64, String> {
        let b = self.take(8)?;
        Ok(u64::from_le_bytes([b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7]]))
    }
    pub fn f32(&mut self) -> Result<f32, String> {
        let b = self.take(4)?;
        let v = f32::from_le_bytes([b[0], b[1], b[2], b[3]]);
        if !v.is_finite() {
            return Err("non-finite f32 rejected".into());
        }
        Ok(v)
    }
    pub fn str(&mut self) -> Result<String, String> {
        let len = self.u16()? as usize;
        if len > MAX_STR_BYTES {
            return Err("string exceeds MAX_STR_BYTES".into());
        }
        let b = self.take(len)?;
        std::str::from_utf8(b)
            .map(|s| s.to_string())
            .map_err(|_| "invalid UTF-8".to_string())
    }
}

pub fn encode_client(msg: &ClientMsg) -> Vec<u8> {
    match msg {
        ClientMsg::LoginReq { account, display_name, appearance_id } => {
            let mut w = BinWriter::new(OP_LOGIN_REQ);
            w.str(account);
            w.str(display_name);
            w.u8(*appearance_id);
            w.finish()
        }
        ClientMsg::MoveInput { seq, x, y, z, yaw_deg, state_flags } => {
            let mut w = BinWriter::new(OP_MOVE_INPUT);
            w.u32(*seq);
            w.f32(*x);
            w.f32(*y);
            w.f32(*z);
            w.f32(*yaw_deg);
            w.u8(*state_flags);
            w.finish()
        }
        ClientMsg::AttackReq { combo_step, dir_x, dir_z } => {
            let mut w = BinWriter::new(OP_ATTACK_REQ);
            w.u8(*combo_step);
            w.f32(*dir_x);
            w.f32(*dir_z);
            w.finish()
        }
        ClientMsg::SkillReq { skill_id, dir_x, dir_z } => {
            let mut w = BinWriter::new(OP_SKILL_REQ);
            w.u8(*skill_id);
            w.f32(*dir_x);
            w.f32(*dir_z);
            w.finish()
        }
        ClientMsg::ChatSend { channel, text } => {
            let mut w = BinWriter::new(OP_CHAT_SEND);
            w.u8(*channel);
            w.str(text);
            w.finish()
        }
        ClientMsg::ZoneTransfer { zone_id } => {
            let mut w = BinWriter::new(OP_ZONE_TRANSFER);
            w.u8(*zone_id);
            w.finish()
        }
        ClientMsg::PartyReq { action, party_id } => {
            let mut w = BinWriter::new(OP_PARTY_REQ);
            w.u8(*action);
            w.u32(*party_id);
            w.finish()
        }
        ClientMsg::Ping { client_time_ms } => {
            let mut w = BinWriter::new(OP_PING);
            w.u64(*client_time_ms);
            w.finish()
        }
    }
}

pub fn decode_client_body(body: &[u8]) -> Result<ClientMsg, String> {
    let mut r = BinReader::new(body);
    let op = r.u16()?;
    match op {
        OP_LOGIN_REQ => Ok(ClientMsg::LoginReq {
            account: r.str()?,
            display_name: r.str()?,
            appearance_id: r.u8()?,
        }),
        OP_MOVE_INPUT => Ok(ClientMsg::MoveInput {
            seq: r.u32()?,
            x: r.f32()?,
            y: r.f32()?,
            z: r.f32()?,
            yaw_deg: r.f32()?,
            state_flags: r.u8()?,
        }),
        OP_ATTACK_REQ => Ok(ClientMsg::AttackReq {
            combo_step: r.u8()?,
            dir_x: r.f32()?,
            dir_z: r.f32()?,
        }),
        OP_SKILL_REQ => Ok(ClientMsg::SkillReq {
            skill_id: r.u8()?,
            dir_x: r.f32()?,
            dir_z: r.f32()?,
        }),
        OP_CHAT_SEND => Ok(ClientMsg::ChatSend {
            channel: r.u8()?,
            text: r.str()?,
        }),
        OP_ZONE_TRANSFER => Ok(ClientMsg::ZoneTransfer { zone_id: r.u8()? }),
        OP_PARTY_REQ => Ok(ClientMsg::PartyReq {
            action: r.u8()?,
            party_id: r.u32()?,
        }),
        OP_PING => Ok(ClientMsg::Ping {
            client_time_ms: r.u64()?,
        }),
        _ => Err(format!("unknown client opcode 0x{op:04x}")),
    }
}

pub fn encode_server(msg: &ServerMsg) -> Vec<u8> {
    match msg {
        ServerMsg::LoginAck {
            ok, entity_id, zone_id, server_tick, hp, max_hp, qi, max_qi,
            level, cultivation, gold, x, y, z, msg,
        } => {
            let mut w = BinWriter::new(OP_LOGIN_ACK);
            w.u8(if *ok { 1 } else { 0 });
            w.u64(*entity_id);
            w.u8(*zone_id);
            w.u64(*server_tick);
            w.i32(*hp);
            w.i32(*max_hp);
            w.i32(*qi);
            w.i32(*max_qi);
            w.u16(*level);
            w.u32(*cultivation);
            w.u32(*gold);
            w.f32(*x);
            w.f32(*y);
            w.f32(*z);
            w.str(msg);
            w.finish()
        }
        ServerMsg::WorldSnapshot { server_tick, zone_id, online_total, entities } => {
            let cnt = entities.len().min(u16::MAX as usize);
            let mut w = BinWriter::with_capacity(OP_WORLD_SNAPSHOT, 32 + cnt * 64);
            w.u64(*server_tick);
            w.u8(*zone_id);
            w.u16(*online_total);
            w.u16(cnt as u16);
            for e in &entities[..cnt] {
                w.u64(e.entity_id);
                w.u8(e.kind);
                w.u8(e.appearance_id);
                w.f32(e.x);
                w.f32(e.y);
                w.f32(e.z);
                w.f32(e.yaw_deg);
                w.i32(e.hp);
                w.i32(e.max_hp);
                w.i32(e.qi);
                w.i32(e.max_qi);
                w.u16(e.level);
                w.u8(e.state_flags);
                w.u32(e.party_id);
                w.str(&e.name);
            }
            w.finish()
        }
        ServerMsg::CombatEvent {
            attacker_id, target_id, skill_id, amount, is_crit, is_dodged,
            target_hp_after, target_max_hp,
        } => {
            let mut w = BinWriter::new(OP_COMBAT_EVENT);
            w.u64(*attacker_id);
            w.u64(*target_id);
            w.u8(*skill_id);
            w.i32(*amount);
            w.u8(if *is_crit { 1 } else { 0 });
            w.u8(if *is_dodged { 1 } else { 0 });
            w.i32(*target_hp_after);
            w.i32(*target_max_hp);
            w.finish()
        }
        ServerMsg::BossTelegraph { boss_id, shape, x, z, radius, yaw_deg, cast_ms } => {
            let mut w = BinWriter::new(OP_BOSS_TELEGRAPH);
            w.u64(*boss_id);
            w.u8(*shape);
            w.f32(*x);
            w.f32(*z);
            w.f32(*radius);
            w.f32(*yaw_deg);
            w.u16(*cast_ms);
            w.finish()
        }
        ServerMsg::ChatBroadcast { channel, sender_id, sender_name, text } => {
            let mut w = BinWriter::new(OP_CHAT_BROADCAST);
            w.u8(*channel);
            w.u64(*sender_id);
            w.str(sender_name);
            w.str(text);
            w.finish()
        }
        ServerMsg::SystemNotice { kind, text } => {
            let mut w = BinWriter::new(OP_SYSTEM_NOTICE);
            w.u8(*kind);
            w.str(text);
            w.finish()
        }
        ServerMsg::PlayerStats {
            entity_id, hp, max_hp, qi, max_qi, level, cultivation, gold, party_id, zone_id,
        } => {
            let mut w = BinWriter::new(OP_PLAYER_STATS);
            w.u64(*entity_id);
            w.i32(*hp);
            w.i32(*max_hp);
            w.i32(*qi);
            w.i32(*max_qi);
            w.u16(*level);
            w.u32(*cultivation);
            w.u32(*gold);
            w.u32(*party_id);
            w.u8(*zone_id);
            w.finish()
        }
        ServerMsg::Pong { client_time_ms, server_tick } => {
            let mut w = BinWriter::new(OP_PONG);
            w.u64(*client_time_ms);
            w.u64(*server_tick);
            w.finish()
        }
    }
}

pub fn decode_server_body(body: &[u8]) -> Result<ServerMsg, String> {
    let mut r = BinReader::new(body);
    let op = r.u16()?;
    match op {
        OP_LOGIN_ACK => Ok(ServerMsg::LoginAck {
            ok: r.u8()? != 0,
            entity_id: r.u64()?,
            zone_id: r.u8()?,
            server_tick: r.u64()?,
            hp: r.i32()?,
            max_hp: r.i32()?,
            qi: r.i32()?,
            max_qi: r.i32()?,
            level: r.u16()?,
            cultivation: r.u32()?,
            gold: r.u32()?,
            x: r.f32()?,
            y: r.f32()?,
            z: r.f32()?,
            msg: r.str()?,
        }),
        OP_WORLD_SNAPSHOT => {
            let server_tick = r.u64()?;
            let zone_id = r.u8()?;
            let online_total = r.u16()?;
            let cnt = r.u16()? as usize;
            let mut entities = Vec::with_capacity(cnt.min(512));
            for _ in 0..cnt {
                entities.push(SnapshotEntity {
                    entity_id: r.u64()?,
                    kind: r.u8()?,
                    appearance_id: r.u8()?,
                    x: r.f32()?,
                    y: r.f32()?,
                    z: r.f32()?,
                    yaw_deg: r.f32()?,
                    hp: r.i32()?,
                    max_hp: r.i32()?,
                    qi: r.i32()?,
                    max_qi: r.i32()?,
                    level: r.u16()?,
                    state_flags: r.u8()?,
                    party_id: r.u32()?,
                    name: Arc::from(r.str()?),
                });
            }
            Ok(ServerMsg::WorldSnapshot { server_tick, zone_id, online_total, entities: Arc::new(entities) })
        }
        OP_COMBAT_EVENT => Ok(ServerMsg::CombatEvent {
            attacker_id: r.u64()?,
            target_id: r.u64()?,
            skill_id: r.u8()?,
            amount: r.i32()?,
            is_crit: r.u8()? != 0,
            is_dodged: r.u8()? != 0,
            target_hp_after: r.i32()?,
            target_max_hp: r.i32()?,
        }),
        OP_BOSS_TELEGRAPH => Ok(ServerMsg::BossTelegraph {
            boss_id: r.u64()?,
            shape: r.u8()?,
            x: r.f32()?,
            z: r.f32()?,
            radius: r.f32()?,
            yaw_deg: r.f32()?,
            cast_ms: r.u16()?,
        }),
        OP_CHAT_BROADCAST => Ok(ServerMsg::ChatBroadcast {
            channel: r.u8()?,
            sender_id: r.u64()?,
            sender_name: r.str()?,
            text: r.str()?,
        }),
        OP_SYSTEM_NOTICE => Ok(ServerMsg::SystemNotice {
            kind: r.u8()?,
            text: r.str()?,
        }),
        OP_PLAYER_STATS => Ok(ServerMsg::PlayerStats {
            entity_id: r.u64()?,
            hp: r.i32()?,
            max_hp: r.i32()?,
            qi: r.i32()?,
            max_qi: r.i32()?,
            level: r.u16()?,
            cultivation: r.u32()?,
            gold: r.u32()?,
            party_id: r.u32()?,
            zone_id: r.u8()?,
        }),
        OP_PONG => Ok(ServerMsg::Pong {
            client_time_ms: r.u64()?,
            server_tick: r.u64()?,
        }),
        _ => Err(format!("unknown server opcode 0x{op:04x}")),
    }
}

pub fn read_frame<R: Read>(stream: &mut R) -> io::Result<Vec<u8>> {
    let mut hdr = [0u8; 4];
    stream.read_exact(&mut hdr)?;
    let len = u32::from_le_bytes(hdr) as usize;
    if len < 2 || len > MAX_FRAME_BYTES {
        return Err(io::Error::new(io::ErrorKind::InvalidData, "invalid frame length"));
    }
    let mut body = vec![0u8; len];
    stream.read_exact(&mut body)?;
    Ok(body)
}

pub fn write_frame<W: Write>(stream: &mut W, frame: &[u8]) -> io::Result<()> {
    stream.write_all(frame)
}
