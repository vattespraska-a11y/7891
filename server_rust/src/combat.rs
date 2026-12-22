//! Server-authoritative real-time ARPG combat math (f64 exact rounding),
//! directional cone/circle hitboxes, dodge i-frames, and 4 Xianxia martial skills.

#[derive(Debug, Clone, Copy)]
pub struct SkillSpec {
    pub id: u8,
    pub name: &'static str,
    pub qi_cost: i32,
    pub cooldown_ms: u64,
    pub range: f32,
    pub cos_half_angle: f32, // -1.0 = 360 degree circle
    pub dmg_mult: f64,
    pub is_heal: bool,
    pub is_dash: bool,
}

pub const SKILL_DASH: u8 = 0; // 踏风瞬步 (i-frames 280ms)
pub const SKILL_CONE: u8 = 1; // 听雨剑气 (120° forward wave)
pub const SKILL_RING: u8 = 2; // 太极剑域 (360° AoE ring)
pub const SKILL_HEAL: u8 = 3; // 灵丹回春 (self + nearby party heal)
pub const SKILL_ULT: u8 = 4;  // 山河剑阵 (heavy AoE finisher)

pub const IFRAME_DURATION_MS: u64 = 280;
pub const MELEE_COOLDOWN_MS: u64 = 320;
pub const MELEE_RANGE: f32 = 3.2;
pub const MELEE_COS_HALF: f32 = 0.25; // ~75° half-angle generous ARPG slash arc

pub fn skill_spec(skill_id: u8) -> Option<SkillSpec> {
    match skill_id {
        SKILL_DASH => Some(SkillSpec {
            id: SKILL_DASH,
            name: "踏风瞬步",
            qi_cost: 0,
            cooldown_ms: 1_100,
            range: 5.0,
            cos_half_angle: -1.0,
            dmg_mult: 0.0,
            is_heal: false,
            is_dash: true,
        }),
        SKILL_CONE => Some(SkillSpec {
            id: SKILL_CONE,
            name: "听雨剑气",
            qi_cost: 12,
            cooldown_ms: 2_500,
            range: 6.5,
            cos_half_angle: 0.45,
            dmg_mult: 1.75,
            is_heal: false,
            is_dash: false,
        }),
        SKILL_RING => Some(SkillSpec {
            id: SKILL_RING,
            name: "太极剑域",
            qi_cost: 18,
            cooldown_ms: 4_500,
            range: 4.8,
            cos_half_angle: -1.0,
            dmg_mult: 1.55,
            is_heal: false,
            is_dash: false,
        }),
        SKILL_HEAL => Some(SkillSpec {
            id: SKILL_HEAL,
            name: "灵丹回春",
            qi_cost: 15,
            cooldown_ms: 6_000,
            range: 10.0,
            cos_half_angle: -1.0,
            dmg_mult: 0.0,
            is_heal: true,
            is_dash: false,
        }),
        SKILL_ULT => Some(SkillSpec {
            id: SKILL_ULT,
            name: "山河剑阵",
            qi_cost: 30,
            cooldown_ms: 10_000,
            range: 7.5,
            cos_half_angle: -1.0,
            dmg_mult: 2.80,
            is_heal: false,
            is_dash: false,
        }),
        _ => None,
    }
}

/// Deterministic f64 damage formula (parity with Shanhe core invariant B-INV-1).
/// Total & overflow-free for all (i32, i32, f64, bool); always returns in [1, i32::MAX].
pub fn compute_damage(atk: i32, def: i32, mult: f64, is_crit: bool) -> i32 {
    let base = atk.saturating_sub(def).max(1) as f64;
    let safe_mult = if mult.is_finite() { mult.clamp(0.1, 100.0) } else { 0.1 };
    let crit = if is_crit { 1.5 } else { 1.0 };
    let raw = (base * safe_mult * crit).round().clamp(1.0, i32::MAX as f64);
    raw as i32
}

pub fn melee_combo_mult(combo_step: u8) -> f64 {
    match combo_step {
        1 => 1.00,
        2 => 1.15,
        _ => 1.45,
    }
}

pub fn hit_in_arc(
    ax: f32,
    az: f32,
    dir_x: f32,
    dir_z: f32,
    tx: f32,
    tz: f32,
    range: f32,
    cos_half_angle: f32,
) -> bool {
    let dx = tx - ax;
    let dz = tz - az;
    let dist_sq = dx * dx + dz * dz;
    if dist_sq > range * range {
        return false;
    }
    if cos_half_angle <= -0.99 || dist_sq < 0.25 {
        return true;
    }
    let dir_len = (dir_x * dir_x + dir_z * dir_z).sqrt();
    if dir_len < 1e-4 {
        return true;
    }
    let fx = dir_x / dir_len;
    let fz = dir_z / dir_len;
    let dist = dist_sq.sqrt();
    let dot = (dx / dist) * fx + (dz / dist) * fz;
    dot >= cos_half_angle
}

pub fn max_hp_for_level(level: u16) -> i32 {
    120 + (level.saturating_sub(1) as i32) * 28
}

pub fn max_qi_for_level(level: u16) -> i32 {
    45 + (level.saturating_sub(1) as i32) * 8
}

pub fn base_atk_for_level(level: u16) -> i32 {
    24 + (level.saturating_sub(1) as i32) * 6
}

pub fn base_def_for_level(level: u16) -> i32 {
    6 + (level.saturating_sub(1) as i32) * 2
}

pub fn exp_for_next_level(level: u16) -> u32 {
    60 + (level as u32) * 45
}
