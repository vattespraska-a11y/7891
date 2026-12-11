use godot::prelude::*;

/// Native combat geometry queries and deterministic damage calculations.
#[derive(GodotClass)]
#[class(base=RefCounted)]
pub struct ShanheCombatEngine {
    base: Base<RefCounted>,
}

#[godot_api]
impl IRefCounted for ShanheCombatEngine {
    fn init(base: Base<RefCounted>) -> Self {
        Self { base }
    }
}

#[godot_api]
impl ShanheCombatEngine {
    /// Returns hit target indices sorted nearest-first within planar cone + vertical tolerance.
    #[func]
    pub fn evaluate_slash_hits(
        &self,
        origin: Vector3,
        forward: Vector3,
        max_range: f32,
        min_dot: f32,
        targets: PackedVector3Array,
    ) -> PackedInt32Array {
        let mut fx = forward.x;
        let mut fz = forward.z;
        let flen = (fx * fx + fz * fz).sqrt();
        if flen > 0.0001 {
            fx /= flen;
            fz /= flen;
        } else {
            fx = 0.0;
            fz = 1.0;
        }

        let range = max_range.max(0.1);
        let slice = targets.as_slice();
        let mut hits: Vec<(f32, i32)> = Vec::new();

        for (idx, t) in slice.iter().enumerate() {
            if (t.y - origin.y).abs() > 2.4 {
                continue;
            }
            let dx = t.x - origin.x;
            let dz = t.z - origin.z;
            let dist = (dx * dx + dz * dz).sqrt();
            if dist > range {
                continue;
            }
            if dist >= 0.85 {
                let dot = (dx / dist) * fx + (dz / dist) * fz;
                if dot < min_dot {
                    continue;
                }
            }
            hits.push((dist, idx as i32));
        }

        hits.sort_by(|a, b| a.0.total_cmp(&b.0));
        let mut out = PackedInt32Array::new();
        out.resize(hits.len());
        let out_slice = out.as_mut_slice();
        for (k, &(_, idx)) in hits.iter().enumerate() {
            out_slice[k] = idx;
        }
        out
    }

    #[func]
    pub fn compute_melee_damage(
        &self,
        base_atk: i32,
        combo_step: i32,
        target_def: i32,
        sword_intent_active: bool,
    ) -> i32 {
        let step_mult = match combo_step {
            1 => 1.0_f32,
            2 => 1.15_f32,
            3 => 1.40_f32,
            _ => 1.0_f32 + 0.15_f32 * ((combo_step - 1).clamp(0, 3) as f32),
        };
        let intent_mult = if sword_intent_active { 1.25_f32 } else { 1.0_f32 };
        let scaled = ((base_atk.max(1) as f32) * step_mult * intent_mult).round() as i32;
        (scaled - target_def.max(0)).max(1)
    }

    #[func]
    pub fn resolve_battle_damage(
        &self,
        atk: i32,
        def: i32,
        multiplier: f64,
        guarding: bool,
        broken: bool,
    ) -> i32 {
        // 使用 f64 与 GDScript roundi(float(atk) * mult) - def 逐点一致，避免 f32 舍入分歧
        let base = ((atk as f64) * multiplier).round() as i32 - def;
        let clamped = base.max(1);
        let after_break = if broken {
            ((clamped as f64) * 1.5_f64).round() as i32
        } else {
            clamped
        };
        if guarding {
            ((after_break as f64) * 0.5_f64).floor() as i32
        } else {
            after_break
        }
    }
}
