use godot::prelude::*;

/// Native world math, terrain baking, chunk window, and NPC spatial budget kernel.
#[derive(GodotClass)]
#[class(base=RefCounted)]
pub struct ShanheWorldKernel {
    base: Base<RefCounted>,
    roads: Vec<[f32; 4]>,
    pois: Vec<(f32, f32, i32)>,
    cells: i32,
    world_size: f32,
    chunk_size: f32,
}

#[inline]
fn smoothstep(edge0: f32, edge1: f32, x: f32) -> f32 {
    let t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

#[inline]
fn lerp(a: f32, b: f32, t: f32) -> f32 {
    a + (b - a) * t
}

#[inline]
fn seg_dist(px: f32, pz: f32, ax: f32, az: f32, bx: f32, bz: f32) -> f32 {
    let abx = bx - ax;
    let abz = bz - az;
    let denom = (abx * abx + abz * abz).max(0.0001);
    let t = (((px - ax) * abx + (pz - az) * abz) / denom).clamp(0.0, 1.0);
    let dx = px - (ax + abx * t);
    let dz = pz - (az + abz * t);
    (dx * dx + dz * dz).sqrt()
}

#[inline]
fn ellipse_smooth(wx: f32, wz: f32, cx: f32, cz: f32, rx: f32, rz: f32, feather: f32) -> f32 {
    let nx = (wx - cx) / rx.max(0.1);
    let nz = (wz - cz) / rz.max(0.1);
    let d = (nx * nx + nz * nz).sqrt();
    let edge0 = 1.0 - feather.clamp(0.05, 0.85);
    1.0 - smoothstep(edge0, 1.0 + feather * 0.25, d)
}

#[godot_api]
impl IRefCounted for ShanheWorldKernel {
    fn init(base: Base<RefCounted>) -> Self {
        Self {
            base,
            roads: Vec::new(),
            pois: Vec::new(),
            cells: 4,
            world_size: 240.0,
            chunk_size: 60.0,
        }
    }
}

#[godot_api]
impl ShanheWorldKernel {
    /// Load road segments [ax, az, bx, bz, ...] and flat POI centers [x, z, feature_id, ...].
    #[func]
    pub fn configure_world(
        &mut self,
        roads_flat: PackedFloat32Array,
        pois_flat: PackedFloat32Array,
        cells: i32,
        world_size: f32,
        chunk_size: f32,
    ) {
        self.roads.clear();
        let rs = roads_flat.as_slice();
        for c in rs.chunks_exact(4) {
            self.roads.push([c[0], c[1], c[2], c[3]]);
        }
        self.pois.clear();
        let ps = pois_flat.as_slice();
        for c in ps.chunks_exact(3) {
            self.pois.push((c[0], c[1], c[2] as i32));
        }
        self.cells = cells.max(1);
        self.world_size = world_size.max(1.0);
        self.chunk_size = chunk_size.max(1.0);
    }

    #[func]
    pub fn road_distance(&self, x: f32, z: f32) -> f32 {
        let mut best = 1.0e9_f32;
        for r in &self.roads {
            let d = seg_dist(x, z, r[0], r[1], r[2], r[3]);
            if d < best {
                best = d;
            }
        }
        best
    }

    /// Feature IDs: 0=wild, 1=village, 2=farmland, 3=bamboo, 4=brook, 5=mountain_road, 6=gate, 7=cliff, 8=shrine.
    #[func]
    pub fn height_at(&self, wx: f32, wz: f32, feature_id: i32) -> f32 {
        let mut h = 0.18 * (wx * 0.043).sin()
            + 0.14 * (wz * 0.051).cos()
            + 0.07 * ((wx + wz) * 0.11).sin();

        match feature_id {
            4 => {
                // brook carve
                let d = seg_dist(wx, wz, -112.0, -54.0, -68.0, -8.0);
                h -= 0.62 * (1.0 - smoothstep(3.0, 7.5, d));
            }
            7 => {
                // eastern cliff rise
                h += smoothstep(96.0, 112.0, wx) * 1.15;
            }
            3 => {
                // bamboo grove micro undulation
                h += (wx * 0.21 + wz * 0.14).sin() * 0.07;
            }
            0 => {
                // gentle surrounding wuxia foothills on outer wilderness chunks only
                let edge_x = smoothstep(115.0, 132.0, wx.abs());
                let edge_z = smoothstep(59.0, 88.0, wz.abs());
                let ridge_mask = edge_x.max(edge_z);
                if ridge_mask > 0.0 {
                    let ridge = 1.8
                        + 1.6 * (wx * 0.037).sin().abs()
                        + 1.2 * (wz * 0.041).cos().abs()
                        + 0.6 * ((wx - wz) * 0.08).sin();
                    h += ridge * ridge_mask;
                }
            }
            _ => {}
        }

        if matches!(feature_id, 1 | 2 | 6 | 8) {
            for &(px, pz, pf) in &self.pois {
                if pf == feature_id {
                    let dx = wx - px;
                    let dz = wz - pz;
                    let d = (dx * dx + dz * dz).sqrt();
                    if d < 9.0 {
                        let t = 1.0 - smoothstep(4.0, 9.0, d);
                        h = lerp(h, 0.16, t * 0.85);
                    }
                }
            }
        }

        let road_d = self.road_distance(wx, wz);
        let rt = 1.0 - smoothstep(1.8, 3.4, road_d);
        h = lerp(h, 0.14, rt * 0.92);
        h
    }

    #[inline]
    fn feature_at_world(&self, wx: f32, wz: f32, region_grid: &[i32]) -> i32 {
        if region_grid.is_empty() {
            return 0;
        }
        let half = self.world_size * 0.5;
        let cx = (((wx + half) / self.chunk_size).floor() as i32).clamp(0, self.cells - 1);
        let cz = (((wz + half) / self.chunk_size).floor() as i32).clamp(0, self.cells - 1);
        let idx = (cz * self.cells + cx) as usize;
        *region_grid.get(idx).unwrap_or(&0)
    }

    /// Generates height, 4-layer splat maps (0=Grass, 1=Rock, 2=DirtRoad, 3=WetFlagstone),
    /// auto-shader mask, and biome tint for baking Terrain3D regions cleanly in milliseconds.
    #[func]
    pub fn sample_terrain_grid(
        &self,
        min_x: f32,
        min_z: f32,
        spacing: f32,
        width: i32,
        depth: i32,
        region_grid: PackedInt32Array,
    ) -> VarDictionary {
        let w = width.max(1) as usize;
        let d = depth.max(1) as usize;
        let count = w * d;
        let grid_slice = region_grid.as_slice();
        let per_cell = grid_slice.len() == count;

        let mut heights = PackedFloat32Array::new();
        heights.resize(count);
        let h_slice = heights.as_mut_slice();

        let mut base_ids = PackedByteArray::new();
        base_ids.resize(count);
        let base_slice = base_ids.as_mut_slice();

        let mut overlay_ids = PackedByteArray::new();
        overlay_ids.resize(count);
        let over_slice = overlay_ids.as_mut_slice();

        let mut blends = PackedByteArray::new();
        blends.resize(count);
        let blend_slice = blends.as_mut_slice();

        let mut auto_flags = PackedByteArray::new();
        auto_flags.resize(count);
        let auto_slice = auto_flags.as_mut_slice();

        let mut tints = PackedByteArray::new();
        tints.resize(count * 4);
        let tint_slice = tints.as_mut_slice();

        let eps = spacing.max(0.25);

        for iz in 0..d {
            let wz = min_z + (iz as f32) * spacing;
            for ix in 0..w {
                let wx = min_x + (ix as f32) * spacing;
                let i = iz * w + ix;
                let fid = if per_cell {
                    grid_slice[i]
                } else {
                    self.feature_at_world(wx, wz, grid_slice)
                };

                let h = self.height_at(wx, wz, fid);
                h_slice[i] = h;

                let fx = if per_cell {
                    grid_slice[iz * w + (ix + 1).min(w - 1)]
                } else {
                    self.feature_at_world(wx + eps, wz, grid_slice)
                };
                let fz = if per_cell {
                    grid_slice[(iz + 1).min(d - 1) * w + ix]
                } else {
                    self.feature_at_world(wx, wz + eps, grid_slice)
                };
                let hx = self.height_at(wx + eps, wz, fx);
                let hz = self.height_at(wx, wz + eps, fz);
                let slope = (((hx - h) / eps).hypot((hz - h) / eps)).clamp(0.0, 4.0);

                let road_d = self.road_distance(wx, wz);

                // Flagstone plazas: village street & courtyard, mountain gate courtyard, shrine yard, stone stairs
                let v_courtyard = ellipse_smooth(wx, wz, -30.0, 39.0, 11.2, 12.2, 0.28);
                let v_street = ellipse_smooth(wx, wz, -30.0, 27.5, 4.4, 9.0, 0.30);
                let gate_plaza = ellipse_smooth(wx, wz, 30.0, 30.0, 10.6, 10.6, 0.28);
                let shrine_yard = ellipse_smooth(wx, wz, 90.0, 30.0, 7.2, 7.2, 0.32);
                let stair_stone = if fid == 5 {
                    1.0 - smoothstep(1.8, 3.0, road_d)
                } else {
                    0.0
                };
                let flagstone_w = v_courtyard
                    .max(v_street)
                    .max(gate_plaza)
                    .max(shrine_yard)
                    .max(stair_stone);

                // Dirt road blend outside stone plazas
                let road_w = 1.0 - smoothstep(1.5, 3.3, road_d);

                // Brook gravel bed & cliff face weights
                let brook_rock_w = if fid == 4 {
                    let bd = seg_dist(wx, wz, -112.0, -54.0, -68.0, -8.0);
                    1.0 - smoothstep(3.2, 6.2, bd)
                } else {
                    0.0
                };
                let cliff_rock_w = if fid == 7 {
                    smoothstep(98.0, 110.0, wx)
                } else {
                    0.0
                };
                let rock_w = brook_rock_w
                    .max(cliff_rock_w)
                    .max(smoothstep(0.62, 1.05, slope));

                let mut base_id: u8 = 0; // Grass
                let mut over_id: u8 = 1; // Rock
                let mut blend_u8: u8 = 0;
                let mut auto_u8: u8 = 1;

                if flagstone_w > 0.12 {
                    auto_u8 = 0;
                    if flagstone_w >= 0.72 {
                        base_id = 3;
                        over_id = 2;
                        blend_u8 = 0;
                    } else {
                        // Feather edges of courtyard flagstones into grass/dirt naturally
                        base_id = if road_w > 0.35 { 2 } else { 0 };
                        over_id = 3;
                        blend_u8 = ((flagstone_w / 0.72).clamp(0.0, 1.0) * 255.0).round() as u8;
                    }
                } else if road_w > 0.10 {
                    auto_u8 = 0;
                    if road_w >= 0.68 {
                        base_id = 2;
                        over_id = 0;
                        blend_u8 = 0;
                    } else {
                        base_id = 0;
                        over_id = 2;
                        blend_u8 = ((road_w / 0.68).clamp(0.0, 1.0) * 255.0).round() as u8;
                    }
                } else if rock_w > 0.20 {
                    auto_u8 = 1;
                    if rock_w >= 0.72 {
                        base_id = 1;
                        over_id = 0;
                        blend_u8 = 0;
                    } else {
                        base_id = 0;
                        over_id = 1;
                        blend_u8 = ((rock_w / 0.72).clamp(0.0, 1.0) * 255.0).round() as u8;
                    }
                }

                base_slice[i] = base_id;
                over_slice[i] = over_id;
                blend_slice[i] = blend_u8;
                auto_slice[i] = auto_u8;

                // Subtle organic albedo tint map (macro variation by region & noise)
                let micro = 0.5
                    + 0.25 * (wx * 0.17 + wz * 0.13).sin()
                    + 0.25 * (wx * 0.43 - wz * 0.39).cos();
                let mut r = 0.92 + (micro - 0.5) * 0.14;
                let mut g = 0.94 + (micro - 0.5) * 0.14;
                let mut b = 0.88 + (micro - 0.5) * 0.12;
                match fid {
                    2 => {
                        // farmland warmer golden soil/grass
                        r *= 1.05;
                        g *= 1.01;
                        b *= 0.88;
                    }
                    3 | 4 => {
                        // bamboo / brook cooler deep jade-moss
                        r *= 0.86;
                        g *= 0.98;
                        b *= 0.92;
                    }
                    8 => {
                        // shrine weathered moss & stone
                        r *= 0.88;
                        g *= 0.90;
                        b *= 0.86;
                    }
                    _ => {}
                }
                if flagstone_w > 0.45 {
                    // subtle damp stone darkening around plaza seams
                    let damp = 0.84 + 0.14 * (wx * 0.71).sin() * (wz * 0.63).cos();
                    r *= damp * 0.94;
                    g *= damp * 0.95;
                    b *= damp * 0.98;
                }
                let t4 = i * 4;
                tint_slice[t4] = (r.clamp(0.25, 1.0) * 255.0) as u8;
                tint_slice[t4 + 1] = (g.clamp(0.25, 1.0) * 255.0) as u8;
                tint_slice[t4 + 2] = (b.clamp(0.25, 1.0) * 255.0) as u8;
                tint_slice[t4 + 3] = 255;
            }
        }

        let mut out = VarDictionary::new();
        out.set("height", &heights);
        out.set("base_id", &base_ids);
        out.set("overlay_id", &overlay_ids);
        out.set("blend", &blends);
        out.set("auto_flag", &auto_flags);
        out.set("tint_rgba", &tints);
        out
    }

    /// Returns per-NPC budget state: 0 = hidden, 1 = visible_frozen, 2 = visible_active.
    #[func]
    pub fn compute_npc_budget(
        &self,
        player_pos: Vector3,
        npc_positions: PackedVector3Array,
        max_budget: i32,
        hide_dist: f32,
        freeze_dist: f32,
    ) -> PackedInt32Array {
        let positions = npc_positions.as_slice();
        let n = positions.len();
        let mut states = PackedInt32Array::new();
        states.resize(n);
        if n == 0 {
            return states;
        }
        let mut ranked: Vec<(f32, usize)> = Vec::with_capacity(n);
        for (idx, p) in positions.iter().enumerate() {
            let dx = p.x - player_pos.x;
            let dy = p.y - player_pos.y;
            let dz = p.z - player_pos.z;
            ranked.push((dx * dx + dy * dy + dz * dz, idx));
        }
        ranked.sort_by(|a, b| a.0.total_cmp(&b.0));

        let hide_sq = hide_dist.max(0.0) * hide_dist.max(0.0);
        let freeze_sq = freeze_dist.max(0.0) * freeze_dist.max(0.0);
        let budget = max_budget.max(0) as usize;
        let out_slice = states.as_mut_slice();

        for (rank, &(dist_sq, idx)) in ranked.iter().enumerate() {
            if rank >= budget || dist_sq > hide_sq {
                out_slice[idx] = 0;
            } else if dist_sq <= freeze_sq {
                out_slice[idx] = 2;
            } else {
                out_slice[idx] = 1;
            }
        }
        states
    }

    /// Returns flat [cx, cz, ...] for active chunk streaming window.
    #[func]
    pub fn compute_chunk_window(&self, px: f32, pz: f32, radius: i32) -> PackedInt32Array {
        let half = self.world_size * 0.5;
        let max_c = (self.cells - 1).max(0);
        let cx = (((px + half) / self.chunk_size).floor() as i32).clamp(0, max_c);
        let cz = (((pz + half) / self.chunk_size).floor() as i32).clamp(0, max_c);
        let r = radius.max(0);
        let mut out = PackedInt32Array::new();
        for dz in -r..=r {
            let nz = cz + dz;
            if nz < 0 || nz >= self.cells {
                continue;
            }
            for dx in -r..=r {
                let nx = cx + dx;
                if nx < 0 || nx >= self.cells {
                    continue;
                }
                out.push(nx);
                out.push(nz);
            }
        }
        out
    }
}
