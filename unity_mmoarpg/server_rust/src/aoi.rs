//! 9-Grid Spatial Area-of-Interest (AOI) index per zone.
//! Guarantees O(1) insert/remove/move and exact 3x3 cell neighborhood visibility symmetry.

use std::collections::{HashMap, HashSet};

pub const AOI_CELL_SIZE: f32 = 24.0;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct CellKey {
    pub zone_id: u8,
    pub cx: i32,
    pub cz: i32,
}

impl CellKey {
    #[inline]
    pub fn from_pos(zone_id: u8, x: f32, z: f32) -> Self {
        Self {
            zone_id,
            cx: (x / AOI_CELL_SIZE).floor() as i32,
            cz: (z / AOI_CELL_SIZE).floor() as i32,
        }
    }
}

#[derive(Default)]
pub struct SpatialAoi {
    cells: HashMap<CellKey, HashSet<u64>>,
    entity_cell: HashMap<u64, CellKey>,
}

impl SpatialAoi {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn upsert(&mut self, entity_id: u64, zone_id: u8, x: f32, z: f32) {
        let next = CellKey::from_pos(zone_id, x, z);
        if let Some(&prev) = self.entity_cell.get(&entity_id) {
            if prev == next {
                return;
            }
            if let Some(set) = self.cells.get_mut(&prev) {
                set.remove(&entity_id);
                if set.is_empty() {
                    self.cells.remove(&prev);
                }
            }
        }
        self.cells.entry(next).or_default().insert(entity_id);
        self.entity_cell.insert(entity_id, next);
    }

    pub fn remove(&mut self, entity_id: u64) {
        if let Some(prev) = self.entity_cell.remove(&entity_id) {
            if let Some(set) = self.cells.get_mut(&prev) {
                set.remove(&entity_id);
                if set.is_empty() {
                    self.cells.remove(&prev);
                }
            }
        }
    }

    /// Returns all entity IDs in the 3x3 cells surrounding `(zone_id, x, z)`.
    /// Invariant: if A is in B's 3x3 neighborhood, B is guaranteed to be in A's 3x3 neighborhood.
    pub fn query_nearby(&self, zone_id: u8, x: f32, z: f32) -> Vec<u64> {
        let center = CellKey::from_pos(zone_id, x, z);
        let mut out = Vec::with_capacity(32);
        for dx in -1..=1 {
            for dz in -1..=1 {
                let key = CellKey {
                    zone_id,
                    cx: center.cx + dx,
                    cz: center.cz + dz,
                };
                if let Some(set) = self.cells.get(&key) {
                    out.extend(set.iter().copied());
                }
            }
        }
        out
    }

    pub fn entity_count(&self) -> usize {
        self.entity_cell.len()
    }

    /// Formal structural invariant check: `entity_cell` and `cells` are bijective.
    pub fn check_invariants(&self) -> bool {
        let mut total = 0usize;
        for (cell, set) in &self.cells {
            if set.is_empty() {
                return false;
            }
            for &id in set {
                if self.entity_cell.get(&id) != Some(cell) {
                    return false;
                }
                total += 1;
            }
        }
        total == self.entity_cell.len()
    }
}
