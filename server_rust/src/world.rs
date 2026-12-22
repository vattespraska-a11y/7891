//! Authoritative 20Hz MMOARPG world simulation:
//! - Multi-zone spatial AOI (`village=0`, `cangwu=1`, `donghai=2`)
//! - Speed-clamped player movement, dodge i-frames, 3-hit combos, 4 Xianxia skills
//! - Patrolling monsters + shared World Boss「苍梧剑魔·玄冥」with telegraphed AoE & shared rewards
//! - Party creation/join/leave, party heal & XP bonus, world/zone/party chat, atomic persistence

use std::collections::HashMap;
use std::sync::Arc;

use crate::aoi::{CellKey, FastMap, SpatialAoi};
use crate::combat::*;
use crate::persistence::{sanitize_account, PersistenceStore, PlayerSaveRecord};
use crate::protocol::{ClientMsg, ServerMsg, SnapshotEntity};

pub const TICK_HZ: u64 = 20;
pub const TICK_MS: u64 = 1000 / TICK_HZ; // 50ms
pub const MAX_PLAYER_SPEED_PER_SEC: f32 = 14.5; // sprint + dash allowance with latency slack
pub const MOVE_BURST_SLACK_M: f32 = 1.25;
pub const MAX_MOVE_BUDGET_M: f32 = MAX_PLAYER_SPEED_PER_SEC * 0.5 + MOVE_BURST_SLACK_M;
pub const WORLD_BOUND_XZ: f32 = 140.0;

pub const ZONE_VILLAGE: u8 = 0;
pub const ZONE_CANGWU: u8 = 1;
pub const ZONE_DONGHAI: u8 = 2;

pub fn zone_name(zone_id: u8) -> &'static str {
    match zone_id {
        ZONE_VILLAGE => "青溪村口",
        ZONE_CANGWU => "苍梧山·断魂谷",
        ZONE_DONGHAI => "东海沧江·听涛古渡",
        _ => "青溪村口",
    }
}

pub fn zone_spawn(zone_id: u8) -> (f32, f32, f32) {
    match zone_id {
        ZONE_VILLAGE => (0.0, 0.0, 6.0),
        ZONE_CANGWU => (0.0, 0.0, 17.5),
        ZONE_DONGHAI => (6.0, 0.0, 6.0),
        _ => (0.0, 0.0, 6.0),
    }
}

#[derive(Debug, Clone)]
pub struct PlayerEntity {
    pub entity_id: u64,
    pub conn_id: u64,
    pub account: String,
    pub name: Arc<str>,
    pub appearance_id: u8,
    pub zone_id: u8,
    pub x: f32,
    pub y: f32,
    pub z: f32,
    pub yaw_deg: f32,
    pub state_flags: u8,
    pub hp: i32,
    pub max_hp: i32,
    pub qi: i32,
    pub max_qi: i32,
    pub level: u16,
    pub cultivation: u32,
    pub gold: u32,
    pub kills: u32,
    pub boss_kills: u32,
    pub party_id: u32,
    pub melee_cd_until_ms: u64,
    pub skill_cd_until: [u64; 5],
    pub iframe_until_ms: u64,
    pub last_move_ms: u64,
    pub move_budget_m: f32,
    pub respawn_at_ms: u64,
}

impl PlayerEntity {
    pub fn to_save(&self) -> PlayerSaveRecord {
        PlayerSaveRecord {
            account: self.account.clone(),
            display_name: self.name.to_string(),
            appearance_id: self.appearance_id,
            zone_id: self.zone_id,
            level: self.level,
            cultivation: self.cultivation,
            gold: self.gold,
            hp: self.hp.max(1),
            qi: self.qi.max(0),
            x: self.x,
            y: self.y,
            z: self.z,
            kills: self.kills,
            boss_kills: self.boss_kills,
        }
    }

    #[inline]
    pub fn to_snapshot(&self) -> SnapshotEntity {
        SnapshotEntity {
            entity_id: self.entity_id,
            kind: 0,
            appearance_id: self.appearance_id,
            x: self.x,
            y: self.y,
            z: self.z,
            yaw_deg: self.yaw_deg,
            hp: self.hp,
            max_hp: self.max_hp,
            qi: self.qi,
            max_qi: self.max_qi,
            level: self.level,
            state_flags: self.state_flags,
            party_id: self.party_id,
            name: Arc::clone(&self.name),
        }
    }
}

#[derive(Debug, Clone)]
pub struct PendingBossCast {
    pub shape: u8,
    pub x: f32,
    pub z: f32,
    pub radius: f32,
    pub yaw_deg: f32,
    pub resolve_at_ms: u64,
    pub dmg_mult: f64,
}

#[derive(Debug, Clone)]
pub struct MobEntity {
    pub entity_id: u64,
    pub name: Arc<str>,
    pub is_boss: bool,
    pub appearance_id: u8,
    pub zone_id: u8,
    pub home_x: f32,
    pub home_z: f32,
    pub x: f32,
    pub y: f32,
    pub z: f32,
    pub yaw_deg: f32,
    pub hp: i32,
    pub max_hp: i32,
    pub level: u16,
    pub atk: i32,
    pub def: i32,
    pub reward_exp: u32,
    pub reward_gold: u32,
    pub aggro_range: f32,
    pub leash_range: f32,
    pub move_speed: f32,
    pub state_flags: u8,
    pub target_player: Option<u64>,
    pub next_attack_ms: u64,
    pub respawn_at_ms: u64,
    pub contributors: HashMap<u64, i32>,
    pub pending_cast: Option<PendingBossCast>,
    pub cast_counter: u32,
}

impl MobEntity {
    pub fn to_snapshot(&self) -> SnapshotEntity {
        SnapshotEntity {
            entity_id: self.entity_id,
            kind: if self.is_boss { 2 } else { 1 },
            appearance_id: self.appearance_id,
            x: self.x,
            y: self.y,
            z: self.z,
            yaw_deg: self.yaw_deg,
            hp: self.hp,
            max_hp: self.max_hp,
            qi: 0,
            max_qi: 0,
            level: self.level,
            state_flags: self.state_flags,
            party_id: 0,
            name: Arc::clone(&self.name),
        }
    }
}

/// Outbound server messages queued during one simulation step: `(conn_id, ServerMsg)`.
pub type Outbox = Vec<(u64, ServerMsg)>;

pub struct WorldState {
    pub tick: u64,
    pub now_ms: u64,
    next_entity_id: u64,
    next_party_id: u32,
    pub aoi: SpatialAoi,
    pub players: FastMap<u64, PlayerEntity>,       // entity_id -> player
    pub conn_to_entity: FastMap<u64, u64>,         // conn_id -> entity_id
    pub mobs: FastMap<u64, MobEntity>,             // entity_id -> mob
    pub store: PersistenceStore,
    rng_state: u64,
    guest_world: bool,
}

impl WorldState {
    pub fn new(store: PersistenceStore) -> Self {
        Self::build(store, false)
    }

    /// Independent guest shard: no account files and no UE-only combat spawns.
    pub fn guest_village() -> Self {
        Self::build(PersistenceStore::new(std::env::temp_dir()), true)
    }

    fn build(store: PersistenceStore, guest_world: bool) -> Self {
        let mut w = Self {
            guest_world,
            tick: 0,
            now_ms: 0,
            next_entity_id: 1_000,
            next_party_id: 1,
            aoi: SpatialAoi::new(),
            players: FastMap::default(),
            conn_to_entity: FastMap::default(),
            mobs: FastMap::default(),
            store,
            rng_state: 0x5EED_2026_1212_CAFE,
        };
        w.spawn_initial_mobs();
        w
    }

    fn next_rand(&mut self) -> u64 {
        // Xorshift64* deterministic PRNG for crit rolls & patrols
        let mut x = self.rng_state;
        x ^= x >> 12;
        x ^= x << 25;
        x ^= x >> 27;
        self.rng_state = x;
        x.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }

    fn alloc_entity_id(&mut self) -> u64 {
        let id = self.next_entity_id;
        self.next_entity_id += 1;
        id
    }

    fn spawn_initial_mobs(&mut self) {
        // Zone 0: 青溪村口 (beginner bandits + village outskirts skirmishers)
        let specs = [
            (ZONE_VILLAGE, "药行打手·甲", false, 4u8, -14.0f32, -16.0f32, 220, 2, 16, 4, 28, 18),
            (ZONE_VILLAGE, "药行打手·乙", false, 4u8, 16.0, -18.0, 220, 2, 16, 4, 28, 18),
            (ZONE_VILLAGE, "山门巡刀客", false, 2u8, 2.0, -34.0, 340, 4, 24, 6, 45, 32),
            // Zone 1: 苍梧山·断魂谷 (mid-tier elites + World Boss)
            (ZONE_CANGWU, "断魂谷刀匪", false, 4u8, -12.0, 18.0, 480, 6, 30, 8, 65, 45),
            (ZONE_CANGWU, "玄冥护法", false, 2u8, 14.0, 14.0, 560, 7, 34, 9, 80, 55),
            (ZONE_CANGWU, "苍梧剑魔·玄冥", true, 2u8, 0.0, 0.0, 3_000, 10, 48, 12, 320, 280),
            // Zone 2: 东海沧江·听涛古渡 (pirates + sea boss)
            (ZONE_DONGHAI, "沧江水寇", false, 4u8, 4.0, -8.0, 520, 7, 32, 8, 75, 52),
            (ZONE_DONGHAI, "听涛剑客·赤蛟", true, 2u8, -10.0, 6.0, 2_600, 9, 44, 11, 280, 240),
        ];
        let practice = [(ZONE_VILLAGE, "青溪木人", false, 0, -30.0, 41.0, 144, 1, 0, 4, 0, 0)];
        let spawns = if self.guest_world { &practice[..] } else { &specs[..] };
        for &(zone, name, is_boss, app, x, z, max_hp, level, atk, def, exp, gold) in spawns {
            let id = self.alloc_entity_id();
            let mob = MobEntity {
                entity_id: id,
                name: Arc::from(name),
                is_boss,
                appearance_id: app,
                zone_id: zone,
                home_x: x,
                home_z: z,
                x,
                y: 0.0,
                z,
                yaw_deg: 0.0,
                hp: max_hp,
                max_hp,
                level,
                atk,
                def,
                reward_exp: exp,
                reward_gold: gold,
                aggro_range: if is_boss { 16.0 } else { 10.0 },
                leash_range: if is_boss { 28.0 } else { 20.0 },
                move_speed: if is_boss { 4.2 } else { 3.4 },
                state_flags: 0,
                target_player: None,
                next_attack_ms: 0,
                respawn_at_ms: 0,
                contributors: HashMap::new(),
                pending_cast: None,
                cast_counter: 0,
            };
            self.aoi.upsert(id, zone, x, z);
            self.mobs.insert(id, mob);
        }
    }

    pub fn handle_disconnect(&mut self, conn_id: u64, out: &mut Outbox) {
        if let Some(eid) = self.conn_to_entity.remove(&conn_id) {
            if let Some(player) = self.players.remove(&eid) {
                if !self.guest_world { let _ = self.store.save_atomic(&player.to_save()); }
                self.aoi.remove(eid);
                self.broadcast_zone_notice(
                    player.zone_id,
                    0,
                    format!("侠客【{}】暂别江湖", player.name),
                    out,
                );
            }
        }
    }

    pub fn handle_client_msg(&mut self, conn_id: u64, msg: ClientMsg, out: &mut Outbox) {
        match msg {
            ClientMsg::LoginReq { account, display_name, appearance_id } => {
                self.on_login(conn_id, &account, &display_name, appearance_id, out);
            }
            ClientMsg::MoveInput { seq: _, x, y, z, yaw_deg, state_flags } => {
                self.on_move(conn_id, x, y, z, yaw_deg, state_flags);
            }
            ClientMsg::AttackReq { combo_step, dir_x, dir_z } => {
                let (step, dx, dz) = if self.guest_world {
                    let Some(p) = self.conn_to_entity.get(&conn_id).and_then(|id| self.players.get(id)) else { return };
                    let (sin, cos) = p.yaw_deg.to_radians().sin_cos();
                    (1, -sin, -cos)
                } else {
                    (combo_step, dir_x, dir_z)
                };
                self.on_melee_attack(conn_id, step, dx, dz, out);
            }
            ClientMsg::SkillReq { skill_id, dir_x, dir_z } => {
                self.on_skill(conn_id, skill_id, dir_x, dir_z, out);
            }
            ClientMsg::ChatSend { channel, text } => {
                self.on_chat(conn_id, channel, &text, out);
            }
            ClientMsg::ZoneTransfer { zone_id } => {
                self.on_zone_transfer(conn_id, zone_id, out);
            }
            ClientMsg::PartyReq { action, party_id } => {
                self.on_party(conn_id, action, party_id, out);
            }
            ClientMsg::Ping { client_time_ms } => {
                out.push((
                    conn_id,
                    ServerMsg::Pong {
                        client_time_ms,
                        server_tick: self.tick,
                    },
                ));
            }
        }
    }

    fn on_login(
        &mut self,
        conn_id: u64,
        raw_account: &str,
        raw_name: &str,
        appearance_id: u8,
        out: &mut Outbox,
    ) {
        if self.conn_to_entity.contains_key(&conn_id) {
            return;
        }
        let account = sanitize_account(raw_account);
        let fallback_name = if raw_name.trim().is_empty() {
            format!("侠客_{account}")
        } else {
            raw_name.trim().chars().take(16).collect()
        };

        // Kick previous active session for same account cleanly (persist first)
        let dup_conn = self
            .players
            .values()
            .find(|p| p.account == account)
            .map(|p| p.conn_id);
        if let Some(old_conn) = dup_conn {
            self.handle_disconnect(old_conn, out);
        }

        let (loaded, recovered) = if self.guest_world {
            (None, false)
        } else {
            self.store.load_or_recover(&account)
        };
        let mut rec = loaded.unwrap_or_else(|| {
            PlayerSaveRecord::default_new(&account, &fallback_name, appearance_id)
        });
        if !raw_name.trim().is_empty() {
            rec.display_name = fallback_name;
        }
        if self.guest_world {
            // Stagger arrivals on the open road south of the Qingxi village square.
            rec.x = -32.0 + (conn_id % 4) as f32 * 1.4;
            rec.z = 43.0 + ((conn_id / 4) % 4) as f32 * 1.6;
        }
        rec.appearance_id = appearance_id.min(2);

        rec.level = rec.level.clamp(1, 99);
        let max_hp = max_hp_for_level(rec.level);
        let max_qi = max_qi_for_level(rec.level);
        let sx = if rec.x.is_finite() { rec.x.clamp(-WORLD_BOUND_XZ, WORLD_BOUND_XZ) } else { 0.0 };
        let sy = if rec.y.is_finite() { rec.y.clamp(-10.0, 60.0) } else { 0.0 };
        let sz = if rec.z.is_finite() { rec.z.clamp(-WORLD_BOUND_XZ, WORLD_BOUND_XZ) } else { 6.0 };
        let eid = self.alloc_entity_id();
        let player = PlayerEntity {
            entity_id: eid,
            conn_id,
            account: rec.account.clone(),
            name: Arc::from(rec.display_name.as_str()),
            appearance_id: rec.appearance_id,
            zone_id: rec.zone_id.min(2),
            x: sx,
            y: sy,
            z: sz,
            yaw_deg: 0.0,
            state_flags: 0,
            hp: rec.hp.clamp(1, max_hp),
            max_hp,
            qi: rec.qi.clamp(0, max_qi),
            max_qi,
            level: rec.level,
            cultivation: rec.cultivation,
            gold: rec.gold,
            kills: rec.kills,
            boss_kills: rec.boss_kills,
            party_id: 0,
            melee_cd_until_ms: 0,
            skill_cd_until: [0; 5],
            iframe_until_ms: 0,
            last_move_ms: self.now_ms,
            move_budget_m: MOVE_BURST_SLACK_M,
            respawn_at_ms: 0,
        };

        let ack = ServerMsg::LoginAck {
            ok: true,
            entity_id: eid,
            zone_id: player.zone_id,
            server_tick: self.tick,
            hp: player.hp,
            max_hp: player.max_hp,
            qi: player.qi,
            max_qi: player.max_qi,
            level: player.level,
            cultivation: player.cultivation,
            gold: player.gold,
            x: player.x,
            y: player.y,
            z: player.z,
            msg: if recovered {
                "已从备份恢复侠客档案，欢迎重返山河！".into()
            } else {
                format!("欢迎踏入【{}】", zone_name(player.zone_id))
            },
        };
        let z_id = player.zone_id;
        let p_name = player.name.clone();
        self.aoi.upsert(eid, player.zone_id, player.x, player.z);
        self.conn_to_entity.insert(conn_id, eid);
        self.players.insert(eid, player);

        out.push((conn_id, ack));
        self.broadcast_zone_notice(z_id, 0, format!("侠客【{p_name}】步入{}", zone_name(z_id)), out);
    }

    fn on_move(&mut self, conn_id: u64, nx: f32, ny: f32, nz: f32, yaw_deg: f32, state_flags: u8) {
        if !nx.is_finite() || !ny.is_finite() || !nz.is_finite() || !yaw_deg.is_finite() {
            return;
        }
        let Some(&eid) = self.conn_to_entity.get(&conn_id) else { return };
        let Some(p) = self.players.get_mut(&eid) else { return };
        if p.hp <= 0 {
            return;
        }
        // Clamp target into world bounds FIRST so dx/dz can never overflow to Inf/NaN.
        let tx = nx.clamp(-WORLD_BOUND_XZ, WORLD_BOUND_XZ);
        let tz = nz.clamp(-WORLD_BOUND_XZ, WORLD_BOUND_XZ);

        // Token-bucket anti-speedhack: replenish budget strictly by real elapsed time (dt_ms=0 adds 0m).
        let dt_ms = self.now_ms.saturating_sub(p.last_move_ms).min(500);
        if dt_ms > 0 {
            p.move_budget_m = (p.move_budget_m + MAX_PLAYER_SPEED_PER_SEC * (dt_ms as f32 / 1000.0))
                .min(MAX_MOVE_BUDGET_M);
            p.last_move_ms = self.now_ms;
        }
        let max_step = p.move_budget_m.max(0.0);
        let dx = tx - p.x;
        let dz = tz - p.z;
        let dist = (dx * dx + dz * dz).sqrt();
        if dist > max_step && dist > 1e-4 {
            let s = max_step / dist;
            p.x = (p.x + dx * s).clamp(-WORLD_BOUND_XZ, WORLD_BOUND_XZ);
            p.z = (p.z + dz * s).clamp(-WORLD_BOUND_XZ, WORLD_BOUND_XZ);
            p.move_budget_m = 0.0;
        } else {
            p.x = tx;
            p.z = tz;
            p.move_budget_m = (p.move_budget_m - dist).max(0.0);
        }
        p.y = ny.clamp(-10.0, 60.0);
        p.yaw_deg = yaw_deg.rem_euclid(360.0);
        p.state_flags = state_flags;
        let (zone_id, x, z) = (p.zone_id, p.x, p.z);
        self.aoi.upsert(eid, zone_id, x, z);
    }

    fn on_melee_attack(&mut self, conn_id: u64, combo_step: u8, dir_x: f32, dir_z: f32, out: &mut Outbox) {
        if !dir_x.is_finite() || !dir_z.is_finite() {
            return;
        }
        let Some(&eid) = self.conn_to_entity.get(&conn_id) else { return };
        let (ax, az, zone_id, atk, qi_gain_ok) = {
            let Some(p) = self.players.get_mut(&eid) else { return };
            if p.hp <= 0 || self.now_ms < p.melee_cd_until_ms {
                return;
            }
            p.melee_cd_until_ms = self.now_ms + MELEE_COOLDOWN_MS;
            if !self.guest_world {
                p.state_flags = 4 + (combo_step.clamp(1, 3) - 1);
            }
            (p.x, p.z, p.zone_id, base_atk_for_level(p.level), true)
        };
        let step = combo_step.clamp(1, 3);
        let mult = melee_combo_mult(step);
        self.apply_player_aoe_damage(eid, zone_id, ax, az, dir_x, dir_z, MELEE_RANGE, MELEE_COS_HALF, atk, mult, step, out);
        if qi_gain_ok {
            if let Some(p) = self.players.get_mut(&eid) {
                p.qi = (p.qi + 3).min(p.max_qi);
            }
        }
    }

    fn on_skill(&mut self, conn_id: u64, skill_id: u8, dir_x: f32, dir_z: f32, out: &mut Outbox) {
        if !dir_x.is_finite() || !dir_z.is_finite() {
            return;
        }
        let Some(spec) = skill_spec(skill_id) else { return };
        let Some(&eid) = self.conn_to_entity.get(&conn_id) else { return };
        let (ax, az, zone_id, atk, party_id) = {
            let Some(p) = self.players.get_mut(&eid) else { return };
            let idx = skill_id as usize;
            if p.hp <= 0 || self.now_ms < p.skill_cd_until[idx] || p.qi < spec.qi_cost {
                return;
            }
            p.qi -= spec.qi_cost;
            p.skill_cd_until[idx] = self.now_ms + spec.cooldown_ms;
            if spec.is_dash {
                p.iframe_until_ms = self.now_ms + IFRAME_DURATION_MS;
                p.state_flags = 3;
                // Advance player along dash direction immediately on server
                let len = (dir_x * dir_x + dir_z * dir_z).sqrt();
                if len > 1e-3 {
                    p.x = (p.x + (dir_x / len) * 3.6).clamp(-140.0, 140.0);
                    p.z = (p.z + (dir_z / len) * 3.6).clamp(-140.0, 140.0);
                }
            } else {
                p.state_flags = 10 + skill_id;
            }
            (p.x, p.z, p.zone_id, base_atk_for_level(p.level), p.party_id)
        };

        if spec.is_dash {
            self.aoi.upsert(eid, zone_id, ax, az);
            self.push_player_stats(eid, out);
            return;
        }

        if spec.is_heal {
            let heal_amt = 35 + atk / 2;
            let nearby = self.aoi.query_nearby(zone_id, ax, az);
            let mut healed = Vec::new();
            for tid in nearby {
                if let Some(tp) = self.players.get_mut(&tid) {
                    if tp.hp <= 0 {
                        continue;
                    }
                    let same_team = tid == eid || (party_id != 0 && tp.party_id == party_id);
                    if same_team {
                        let d2 = (tp.x - ax).powi(2) + (tp.z - az).powi(2);
                        if d2 <= spec.range * spec.range {
                            tp.hp = (tp.hp + heal_amt).min(tp.max_hp);
                            healed.push((tid, tp.hp, tp.max_hp));
                        }
                    }
                }
            }
            for (tid, hp_after, max_hp) in healed {
                self.broadcast_aoi(
                    zone_id,
                    ax,
                    az,
                    ServerMsg::CombatEvent {
                        attacker_id: eid,
                        target_id: tid,
                        skill_id: 10 + skill_id,
                        amount: -heal_amt,
                        is_crit: false,
                        is_dodged: false,
                        target_hp_after: hp_after,
                        target_max_hp: max_hp,
                    },
                    out,
                );
                self.push_player_stats(tid, out);
            }
            return;
        }

        self.apply_player_aoe_damage(
            eid,
            zone_id,
            ax,
            az,
            dir_x,
            dir_z,
            spec.range,
            spec.cos_half_angle,
            atk,
            spec.dmg_mult,
            10 + skill_id,
            out,
        );
        self.push_player_stats(eid, out);
    }

    #[allow(clippy::too_many_arguments)]
    fn apply_player_aoe_damage(
        &mut self,
        attacker_id: u64,
        zone_id: u8,
        ax: f32,
        az: f32,
        dir_x: f32,
        dir_z: f32,
        range: f32,
        cos_half: f32,
        atk: i32,
        mult: f64,
        event_skill_id: u8,
        out: &mut Outbox,
    ) {
        let nearby = self.aoi.query_nearby(zone_id, ax, az);
        let mut killed_mobs: Vec<u64> = Vec::new();
        for tid in nearby {
            let hit = match self.mobs.get(&tid) {
                Some(m) if m.hp > 0 && m.zone_id == zone_id => {
                    hit_in_arc(ax, az, dir_x, dir_z, m.x, m.z, range, cos_half)
                }
                _ => false,
            };
            if !hit {
                continue;
            }
            let is_crit = (self.next_rand() % 100) < 18;
            let (dmg, hp_after, max_hp, mx, mz) = {
                let m = self.mobs.get_mut(&tid).unwrap();
                let dmg = compute_damage(atk, m.def, mult, is_crit);
                m.hp = (m.hp - dmg).max(0);
                if !self.guest_world {
                    *m.contributors.entry(attacker_id).or_insert(0) += dmg;
                    m.target_player.get_or_insert(attacker_id);
                }
                if m.hp == 0 {
                    m.respawn_at_ms = self.now_ms + if m.is_boss { 30_000 } else { 10_000 };
                    m.pending_cast = None;
                    m.target_player = None;
                    killed_mobs.push(tid);
                }
                (dmg, m.hp, m.max_hp, m.x, m.z)
            };
            self.broadcast_aoi(
                zone_id,
                mx,
                mz,
                ServerMsg::CombatEvent {
                    attacker_id,
                    target_id: tid,
                    skill_id: event_skill_id,
                    amount: dmg,
                    is_crit,
                    is_dodged: false,
                    target_hp_after: hp_after,
                    target_max_hp: max_hp,
                },
                out,
            );
        }

        for mid in killed_mobs {
            // Evict dead mobs from spatial AOI until respawn to keep queries lean
            self.aoi.remove(mid);
            if !self.guest_world {
                self.reward_mob_kill(mid, out);
            }
        }
    }

    fn reward_mob_kill(&mut self, mob_id: u64, out: &mut Outbox) {
        let (mob_name, is_boss, zone_id, reward_exp, reward_gold, contributors) = {
            let Some(m) = self.mobs.get_mut(&mob_id) else { return };
            let c = std::mem::take(&mut m.contributors);
            (m.name.clone(), m.is_boss, m.zone_id, m.reward_exp, m.reward_gold, c)
        };
        // Include party members in the same zone for co-op shared rewards
        let mut recipient_ids: Vec<u64> = contributors.keys().copied().collect();
        let contrib_parties: Vec<u32> = recipient_ids
            .iter()
            .filter_map(|pid| self.players.get(pid).map(|p| p.party_id))
            .filter(|&gid| gid != 0)
            .collect();
        for (pid, p) in &self.players {
            if p.zone_id == zone_id && p.party_id != 0 && contrib_parties.contains(&p.party_id) && !recipient_ids.contains(pid) {
                recipient_ids.push(*pid);
            }
        }

        for pid in recipient_ids {
            let mut leveled = None;
            let save_rec = if let Some(p) = self.players.get_mut(&pid) {
                p.cultivation = p.cultivation.saturating_add(reward_exp);
                p.gold = p.gold.saturating_add(reward_gold);
                p.kills = p.kills.saturating_add(1);
                if is_boss {
                    p.boss_kills = p.boss_kills.saturating_add(1);
                }
                while p.cultivation >= exp_for_next_level(p.level) && p.level < 99 {
                    p.cultivation -= exp_for_next_level(p.level);
                    p.level += 1;
                    p.max_hp = max_hp_for_level(p.level);
                    p.max_qi = max_qi_for_level(p.level);
                    p.hp = p.max_hp;
                    p.qi = p.max_qi;
                    leveled = Some((p.name.to_string(), p.level));
                }
                Some(p.to_save())
            } else {
                None
            };
            if let Some(rec) = save_rec {
                let _ = self.store.save_atomic(&rec);
            }
            self.push_player_stats(pid, out);
            if let Some((pname, lv)) = leveled {
                self.broadcast_all_notice(3, format!("【破境】侠客 {pname} 突破至第 {lv} 重！"), out);
            }
        }

        if is_boss {
            self.broadcast_all_notice(
                2,
                format!(
                    "【天下传书】世界首领「{mob_name}」在{}被群侠合力斩落！参战侠士各得修为 +{reward_exp}、银两 +{reward_gold}！",
                    zone_name(zone_id)
                ),
                out,
            );
        }
    }

    fn on_chat(&mut self, conn_id: u64, channel: u8, text: &str, out: &mut Outbox) {
        let trimmed = text.trim();
        if trimmed.is_empty() {
            return;
        }
        let Some(&eid) = self.conn_to_entity.get(&conn_id) else { return };
        let Some(sender) = self.players.get(&eid) else { return };
        let msg = ServerMsg::ChatBroadcast {
            channel,
            sender_id: eid,
            sender_name: sender.name.to_string(),
            text: trimmed.chars().take(120).collect(),
        };
        let s_zone = sender.zone_id;
        let s_party = sender.party_id;
        for p in self.players.values() {
            let deliver = match channel {
                0 => true,                              // world
                1 => p.zone_id == s_zone,               // zone
                2 => s_party != 0 && p.party_id == s_party, // party
                _ => p.zone_id == s_zone,
            };
            if deliver {
                out.push((p.conn_id, msg.clone()));
            }
        }
    }

    fn on_zone_transfer(&mut self, conn_id: u64, zone_id: u8, out: &mut Outbox) {
        if self.guest_world || zone_id > ZONE_DONGHAI {
            return;
        }
        let Some(&eid) = self.conn_to_entity.get(&conn_id) else { return };
        let (sx, sy, sz) = zone_spawn(zone_id);
        let save_rec = if let Some(p) = self.players.get_mut(&eid) {
            p.zone_id = zone_id;
            p.x = sx;
            p.y = sy;
            p.z = sz;
            p.hp = p.max_hp;
            p.qi = p.max_qi;
            self.aoi.upsert(eid, zone_id, sx, sz);
            Some(p.to_save())
        } else {
            None
        };
        if let Some(rec) = save_rec {
            let _ = self.store.save_atomic(&rec);
        }
        self.push_player_stats(eid, out);
        out.push((
            conn_id,
            ServerMsg::SystemNotice {
                kind: 0,
                text: format!("御剑传送：已抵达【{}】", zone_name(zone_id)),
            },
        ));
    }

    fn on_party(&mut self, conn_id: u64, action: u8, party_id: u32, out: &mut Outbox) {
        let Some(&eid) = self.conn_to_entity.get(&conn_id) else { return };
        let notice = match action {
            0 => {
                let gid = self.next_party_id;
                self.next_party_id += 1;
                if let Some(p) = self.players.get_mut(&eid) {
                    p.party_id = gid;
                }
                if self.guest_world { format!("已创建小队 #{gid}，把队号告诉同伴即可入队") }
                else { format!("已创建小队（队号 #{gid}），队友可共享疗伤与击杀修为") }
            }
            1 if party_id > 0 => {
                let exists = self.players.values().any(|p| p.party_id == party_id);
                if exists {
                    if let Some(p) = self.players.get_mut(&eid) {
                        p.party_id = party_id;
                    }
                    format!("已加入小队 #{party_id}")
                } else {
                    format!("小队 #{party_id} 不存在")
                }
            }
            2 => {
                if let Some(p) = self.players.get_mut(&eid) {
                    p.party_id = 0;
                }
                "已离开小队".to_string()
            }
            _ => return,
        };
        self.push_player_stats(eid, out);
        out.push((conn_id, ServerMsg::SystemNotice { kind: 4, text: notice }));
    }

    /// Advances the authoritative simulation by one fixed 50ms tick (20 Hz) and emits AOI snapshots.
    pub fn step_tick(&mut self, out: &mut Outbox) {
        self.tick += 1;
        self.now_ms = self.tick * TICK_MS;

        // 1. Player passive Qi/HP regen + death respawn (3s)
        let mut respawned: Vec<u64> = Vec::new();
        for p in self.players.values_mut() {
            if p.hp <= 0 {
                if self.now_ms >= p.respawn_at_ms {
                    let (sx, sy, sz) = zone_spawn(p.zone_id);
                    p.hp = p.max_hp;
                    p.qi = p.max_qi;
                    p.x = sx;
                    p.y = sy;
                    p.z = sz;
                    respawned.push(p.entity_id);
                }
            } else if self.tick % 20 == 0 {
                p.qi = (p.qi + 3).min(p.max_qi);
                p.hp = (p.hp + 2).min(p.max_hp);
            }
        }
        for pid in respawned {
            if let Some(p) = self.players.get(&pid) {
                self.aoi.upsert(pid, p.zone_id, p.x, p.z);
            }
            self.push_player_stats(pid, out);
        }

        // 2. Monster & World Boss AI + telegraphed AoE resolution
        self.step_mobs(out);

        // 3. Emit AOI-filtered 20 Hz WorldSnapshot to every connected player
        self.emit_snapshots(out);
    }

    fn step_mobs(&mut self, out: &mut Outbox) {
        let mob_ids: Vec<u64> = self.mobs.keys().copied().collect();
        let dt = TICK_MS as f32 / 1000.0;
        let mut nearby_buf: Vec<u64> = Vec::with_capacity(64);

        for mid in mob_ids {
            // Check respawn
            let is_dead = self.mobs.get(&mid).map(|m| m.hp <= 0).unwrap_or(true);
            if is_dead {
                let mut respawn_notice = None;
                if let Some(m) = self.mobs.get_mut(&mid) {
                    if self.now_ms >= m.respawn_at_ms {
                        m.hp = m.max_hp;
                        m.x = m.home_x;
                        m.z = m.home_z;
                        m.target_player = None;
                        m.contributors.clear();
                        m.pending_cast = None;
                        m.state_flags = 0;
                        self.aoi.upsert(mid, m.zone_id, m.x, m.z);
                        if m.is_boss {
                            respawn_notice = Some((m.zone_id, m.name.to_string()));
                        }
                    }
                }
                if let Some((zid, bname)) = respawn_notice {
                    self.broadcast_all_notice(1, format!("【妖气重燃】世界首领「{bname}」已现身{}！", zone_name(zid)), out);
                }
                continue;
            }

            // Training targets share the respawn timer but never chase or retaliate.
            if self.guest_world { continue; }

            // Resolve pending boss telegraph if cast timer elapsed
            let ready_cast = self
                .mobs
                .get(&mid)
                .and_then(|m| m.pending_cast.as_ref().filter(|c| self.now_ms >= c.resolve_at_ms).cloned());
            if let Some(cast) = ready_cast {
                let (zone_id, atk) = {
                    let m = self.mobs.get_mut(&mid).unwrap();
                    m.pending_cast = None;
                    m.state_flags = 5;
                    (m.zone_id, m.atk)
                };
                self.resolve_boss_aoe(mid, zone_id, atk, &cast, out);
                continue;
            }

            // Find nearest live player in aggro/leash range (squared distance in inner loop)
            let (zone_id, mx, mz, home_x, home_z, aggro_r, leash_r, is_boss, move_speed, next_atk_ms, atk, cur_cast) = {
                let m = self.mobs.get(&mid).unwrap();
                (m.zone_id, m.x, m.z, m.home_x, m.home_z, m.aggro_range, m.leash_range, m.is_boss, m.move_speed, m.next_attack_ms, m.atk, m.pending_cast.is_some())
            };
            if cur_cast {
                continue;
            }

            self.aoi.query_nearby_into(zone_id, mx, mz, &mut nearby_buf);
            let aggro_r2 = aggro_r * aggro_r;
            let leash_r2 = leash_r * leash_r;
            let mut best_target: Option<(u64, f32, f32, f32)> = None;
            for &eid in &nearby_buf {
                if let Some(p) = self.players.get(&eid) {
                    if p.hp <= 0 || p.zone_id != zone_id {
                        continue;
                    }
                    let d2 = (p.x - mx).powi(2) + (p.z - mz).powi(2);
                    if d2 <= aggro_r2 && best_target.map(|b| d2 < b.3).unwrap_or(true) {
                        let home_d2 = (p.x - home_x).powi(2) + (p.z - home_z).powi(2);
                        if home_d2 <= leash_r2 {
                            best_target = Some((eid, p.x, p.z, d2));
                        }
                    }
                }
            }

            if let Some((pid, px, pz, dist_sq)) = best_target {
                let dist = dist_sq.sqrt();
                let dx = px - mx;
                let dz = pz - mz;
                let yaw = dx.atan2(dz).to_degrees().rem_euclid(360.0);
                let atk_reach = if is_boss { 4.2 } else { 2.5 };

                if dist > atk_reach {
                    let step = (move_speed * dt).min(dist - atk_reach * 0.8);
                    let nx = mx + (dx / dist) * step;
                    let nz = mz + (dz / dist) * step;
                    if let Some(m) = self.mobs.get_mut(&mid) {
                        m.x = nx;
                        m.z = nz;
                        m.yaw_deg = yaw;
                        m.state_flags = 1;
                        m.target_player = Some(pid);
                    }
                    self.aoi.upsert(mid, zone_id, nx, nz);
                } else if self.now_ms >= next_atk_ms {
                    let do_boss_aoe = {
                        let m = self.mobs.get_mut(&mid).unwrap();
                        m.yaw_deg = yaw;
                        m.cast_counter += 1;
                        m.next_attack_ms = self.now_ms + if is_boss { 2_200 } else { 1_600 };
                        is_boss && (m.cast_counter % 3 == 0)
                    };
                    if do_boss_aoe {
                        let cast = PendingBossCast {
                            shape: 0,
                            x: px,
                            z: pz,
                            radius: 5.2,
                            yaw_deg: yaw,
                            resolve_at_ms: self.now_ms + 1_100,
                            dmg_mult: 1.65,
                        };
                        if let Some(m) = self.mobs.get_mut(&mid) {
                            m.pending_cast = Some(cast.clone());
                            m.state_flags = 6; // telegraphing
                        }
                        self.broadcast_aoi(
                            zone_id,
                            mx,
                            mz,
                            ServerMsg::BossTelegraph {
                                boss_id: mid,
                                shape: cast.shape,
                                x: cast.x,
                                z: cast.z,
                                radius: cast.radius,
                                yaw_deg: cast.yaw_deg,
                                cast_ms: 1_100,
                            },
                            out,
                        );
                    } else {
                        self.apply_mob_hit_player(mid, pid, zone_id, atk, 1.0, out);
                    }
                }
            } else {
                // Return smoothly to home leash point
                let dx = home_x - mx;
                let dz = home_z - mz;
                let d = (dx * dx + dz * dz).sqrt();
                if d > 0.4 {
                    let step = (move_speed * dt).min(d);
                    let nx = mx + (dx / d) * step;
                    let nz = mz + (dz / d) * step;
                    if let Some(m) = self.mobs.get_mut(&mid) {
                        m.x = nx;
                        m.z = nz;
                        m.yaw_deg = dx.atan2(dz).to_degrees().rem_euclid(360.0);
                        m.state_flags = 1;
                        m.target_player = None;
                    }
                    self.aoi.upsert(mid, zone_id, nx, nz);
                } else if let Some(m) = self.mobs.get_mut(&mid) {
                    m.state_flags = 0;
                    m.target_player = None;
                }
            }
        }
    }

    fn resolve_boss_aoe(
        &mut self,
        boss_id: u64,
        zone_id: u8,
        atk: i32,
        cast: &PendingBossCast,
        out: &mut Outbox,
    ) {
        let nearby = self.aoi.query_nearby(zone_id, cast.x, cast.z);
        for eid in nearby {
            let in_circle = self
                .players
                .get(&eid)
                .map(|p| p.hp > 0 && p.zone_id == zone_id && ((p.x - cast.x).powi(2) + (p.z - cast.z).powi(2)) <= cast.radius * cast.radius)
                .unwrap_or(false);
            if in_circle {
                self.apply_mob_hit_player(boss_id, eid, zone_id, atk, cast.dmg_mult, out);
            }
        }
    }

    fn apply_mob_hit_player(
        &mut self,
        mob_id: u64,
        player_id: u64,
        zone_id: u8,
        mob_atk: i32,
        mult: f64,
        out: &mut Outbox,
    ) {
        let (px, pz, dodged, dmg, hp_after, max_hp) = {
            let Some(p) = self.players.get_mut(&player_id) else { return };
            if p.hp <= 0 {
                return;
            }
            if self.now_ms < p.iframe_until_ms {
                (p.x, p.z, true, 0, p.hp, p.max_hp)
            } else {
                let d = compute_damage(mob_atk, base_def_for_level(p.level), mult, false);
                p.hp = (p.hp - d).max(0);
                if p.hp == 0 {
                    p.respawn_at_ms = self.now_ms + 3_000;
                }
                (p.x, p.z, false, d, p.hp, p.max_hp)
            }
        };
        self.broadcast_aoi(
            zone_id,
            px,
            pz,
            ServerMsg::CombatEvent {
                attacker_id: mob_id,
                target_id: player_id,
                skill_id: 20,
                amount: dmg,
                is_crit: false,
                is_dodged: dodged,
                target_hp_after: hp_after,
                target_max_hp: max_hp,
            },
            out,
        );
        self.push_player_stats(player_id, out);
    }

    fn emit_snapshots(&self, out: &mut Outbox) {
        if self.players.is_empty() {
            return;
        }
        let online_total = self.players.len().min(u16::MAX as usize) as u16;
        // Cell-grouped snapshot construction: every player in the same AOI cell sees the exact
        // same 3x3 neighborhood, cutting O(P^2) cloning down to O(Cells * Nearby).
        let mut cell_cache: FastMap<u64, Arc<Vec<SnapshotEntity>>> = FastMap::default();
        let mut nearby_buf: Vec<u64> = Vec::with_capacity(64);
        out.reserve(self.players.len());

        for p in self.players.values() {
            let cell = self
                .aoi
                .cell_of(p.entity_id)
                .unwrap_or_else(|| CellKey::from_pos(p.zone_id, p.x, p.z));
            let packed = cell.pack();
            let entities = match cell_cache.get(&packed) {
                Some(cached) => Arc::clone(cached),
                None => {
                    self.aoi.query_nearby_cell_into(cell, &mut nearby_buf);
                    let mut list = Vec::with_capacity(nearby_buf.len());
                    for &id in &nearby_buf {
                        if let Some(op) = self.players.get(&id) {
                            let mut snapshot = op.to_snapshot();
                            if self.guest_world {
                                // Keep an idle gap between swings for animation edge detection.
                                snapshot.state_flags &= 1;
                                if op.melee_cd_until_ms.saturating_sub(self.now_ms) > 100 {
                                    snapshot.state_flags |= 2;
                                }
                            }
                            list.push(snapshot);
                        } else if let Some(m) = self.mobs.get(&id) {
                            if m.hp > 0 {
                                list.push(m.to_snapshot());
                            }
                        }
                    }
                    let arc = Arc::new(list);
                    cell_cache.insert(packed, Arc::clone(&arc));
                    arc
                }
            };
            out.push((
                p.conn_id,
                ServerMsg::WorldSnapshot {
                    server_tick: self.tick,
                    zone_id: p.zone_id,
                    online_total,
                    entities,
                },
            ));
        }
    }

    fn push_player_stats(&self, eid: u64, out: &mut Outbox) {
        if let Some(p) = self.players.get(&eid) {
            out.push((
                p.conn_id,
                ServerMsg::PlayerStats {
                    entity_id: p.entity_id,
                    hp: p.hp,
                    max_hp: p.max_hp,
                    qi: p.qi,
                    max_qi: p.max_qi,
                    level: p.level,
                    cultivation: p.cultivation,
                    gold: p.gold,
                    party_id: p.party_id,
                    zone_id: p.zone_id,
                },
            ));
        }
    }

    fn broadcast_aoi(&self, zone_id: u8, x: f32, z: f32, msg: ServerMsg, out: &mut Outbox) {
        for eid in self.aoi.query_nearby(zone_id, x, z) {
            if let Some(p) = self.players.get(&eid) {
                out.push((p.conn_id, msg.clone()));
            }
        }
    }

    fn broadcast_zone_notice(&self, zone_id: u8, kind: u8, text: String, out: &mut Outbox) {
        let msg = ServerMsg::SystemNotice { kind, text };
        for p in self.players.values() {
            if p.zone_id == zone_id {
                out.push((p.conn_id, msg.clone()));
            }
        }
    }

    fn broadcast_all_notice(&self, kind: u8, text: String, out: &mut Outbox) {
        let msg = ServerMsg::SystemNotice { kind, text };
        for p in self.players.values() {
            out.push((p.conn_id, msg.clone()));
        }
    }
}
