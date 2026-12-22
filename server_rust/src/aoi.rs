//! High-performance 9-Grid Spatial Area-of-Interest (AOI) index per zone.
//! Packed u64 cell keys + inline FxHasher + flat Vec buckets + zero-alloc query_nearby_into.
//! Guarantees O(1) insert/remove/move and exact 3x3 cell neighborhood visibility symmetry.

use std::collections::HashMap;
use std::hash::{BuildHasherDefault, Hasher};

pub const AOI_CELL_SIZE: f32 = 24.0;
const CELL_COORD_MASK: u64 = 0x00FF_FFFF; // 24-bit signed cell coord (±8.38M cells = ±200M meters)

/// Fast non-cryptographic integer hasher (zero external crates).
#[derive(Default)]
pub struct FxHasher {
    hash: u64,
}

impl Hasher for FxHasher {
    #[inline]
    fn finish(&self) -> u64 {
        self.hash
    }
    #[inline]
    fn write(&mut self, bytes: &[u8]) {
        let mut h = self.hash;
        for &b in bytes {
            h = (h.rotate_left(5) ^ (b as u64)).wrapping_mul(0x517C_C1B7_2722_0A95);
        }
        self.hash = h;
    }
    #[inline]
    fn write_u64(&mut self, i: u64) {
        self.hash = (self.hash.rotate_left(5) ^ i).wrapping_mul(0x517C_C1B7_2722_0A95);
    }
}

pub type FastMap<K, V> = HashMap<K, V, BuildHasherDefault<FxHasher>>;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct CellKey {
    pub zone_id: u8,
    pub cx: i32,
    pub cz: i32,
}

impl CellKey {
    #[inline]
    pub fn from_pos(zone_id: u8, x: f32, z: f32) -> Self {
        // Guard against NaN / Inf poisoning cell coordinates
        let sx = if x.is_finite() { x.clamp(-1_000_000.0, 1_000_000.0) } else { 0.0 };
        let sz = if z.is_finite() { z.clamp(-1_000_000.0, 1_000_000.0) } else { 0.0 };
        Self {
            zone_id,
            cx: (sx / AOI_CELL_SIZE).floor() as i32,
            cz: (sz / AOI_CELL_SIZE).floor() as i32,
        }
    }

    #[inline]
    pub fn pack(self) -> u64 {
        ((self.zone_id as u64) << 48)
            | (((self.cx as u32 as u64) & CELL_COORD_MASK) << 24)
            | ((self.cz as u32 as u64) & CELL_COORD_MASK)
    }

    #[inline]
    pub fn offset(self, dx: i32, dz: i32) -> u64 {
        Self {
            zone_id: self.zone_id,
            cx: self.cx.wrapping_add(dx),
            cz: self.cz.wrapping_add(dz),
        }
        .pack()
    }
}

#[derive(Default)]
pub struct SpatialAoi {
    cells: FastMap<u64, Vec<u64>>,
    entity_cell: FastMap<u64, CellKey>,
}

impl SpatialAoi {
    pub fn new() -> Self {
        Self {
            cells: FastMap::default(),
            entity_cell: FastMap::default(),
        }
    }

    #[inline]
    pub fn cell_of(&self, entity_id: u64) -> Option<CellKey> {
        self.entity_cell.get(&entity_id).copied()
    }

    pub fn upsert(&mut self, entity_id: u64, zone_id: u8, x: f32, z: f32) {
        let next = CellKey::from_pos(zone_id, x, z);
        if let Some(&prev) = self.entity_cell.get(&entity_id) {
            if prev == next {
                return;
            }
            let prev_key = prev.pack();
            if let Some(vec) = self.cells.get_mut(&prev_key) {
                if let Some(pos) = vec.iter().position(|&id| id == entity_id) {
                    vec.swap_remove(pos);
                }
                if vec.is_empty() {
                    self.cells.remove(&prev_key);
                }
            }
        }
        self.cells.entry(next.pack()).or_default().push(entity_id);
        self.entity_cell.insert(entity_id, next);
    }

    pub fn remove(&mut self, entity_id: u64) {
        if let Some(prev) = self.entity_cell.remove(&entity_id) {
            let prev_key = prev.pack();
            if let Some(vec) = self.cells.get_mut(&prev_key) {
                if let Some(pos) = vec.iter().position(|&id| id == entity_id) {
                    vec.swap_remove(pos);
                }
                if vec.is_empty() {
                    self.cells.remove(&prev_key);
                }
            }
        }
    }

    /// Zero-allocation query into caller-supplied scratch buffer.
    #[inline]
    pub fn query_nearby_cell_into(&self, center: CellKey, out: &mut Vec<u64>) {
        out.clear();
        for dx in -1..=1 {
            for dz in -1..=1 {
                if let Some(vec) = self.cells.get(&center.offset(dx, dz)) {
                    out.extend_from_slice(vec);
                }
            }
        }
    }

    /// Zero-allocation query around `(zone_id, x, z)` into caller-supplied buffer.
    #[inline]
    pub fn query_nearby_into(&self, zone_id: u8, x: f32, z: f32, out: &mut Vec<u64>) {
        self.query_nearby_cell_into(CellKey::from_pos(zone_id, x, z), out);
    }

    /// Convenience allocating query returning all entity IDs in the 3x3 cells surrounding `(zone_id, x, z)`.
    /// Invariant: if A is in B's 3x3 neighborhood, B is guaranteed to be in A's 3x3 neighborhood.
    pub fn query_nearby(&self, zone_id: u8, x: f32, z: f32) -> Vec<u64> {
        let mut out = Vec::with_capacity(32);
        self.query_nearby_into(zone_id, x, z, &mut out);
        out
    }

    pub fn entity_count(&self) -> usize {
        self.entity_cell.len()
    }

    /// Formal structural invariant check: `entity_cell` and `cells` are bijective, non-empty, no duplicates.
    pub fn check_invariants(&self) -> bool {
        let mut total = 0usize;
        for (&packed_cell, vec) in &self.cells {
            if vec.is_empty() {
                return false;
            }
            for (i, &id) in vec.iter().enumerate() {
                match self.entity_cell.get(&id) {
                    Some(ck) if ck.pack() == packed_cell => {}
                    _ => return false,
                }
                if vec[i + 1..].contains(&id) {
                    return false;
                }
                total += 1;
            }
        }
        total == self.entity_cell.len()
    }
}
