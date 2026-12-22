//! Atomic crash-safe character persistence (`write .tmp -> readback verify -> backup .bak -> rename`).
//! Mirrors Shanhe SaveManager atomic invariant S-INV-1 with zero external JSON crate dependencies.

use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, PartialEq)]
pub struct PlayerSaveRecord {
    pub account: String,
    pub display_name: String,
    pub appearance_id: u8,
    pub zone_id: u8,
    pub level: u16,
    pub cultivation: u32,
    pub gold: u32,
    pub hp: i32,
    pub qi: i32,
    pub x: f32,
    pub y: f32,
    pub z: f32,
    pub kills: u32,
    pub boss_kills: u32,
}

impl PlayerSaveRecord {
    pub fn default_new(account: &str, display_name: &str, appearance_id: u8) -> Self {
        Self {
            account: sanitize_account(account),
            display_name: display_name.to_string(),
            appearance_id: appearance_id.min(2),
            zone_id: 0,
            level: 1,
            cultivation: 0,
            gold: 50,
            hp: 120,
            qi: 45,
            x: 0.0,
            y: 0.0,
            z: 6.0,
            kills: 0,
            boss_kills: 0,
        }
    }

    pub fn serialize_kv(&self) -> String {
        format!(
            "schema=1\naccount={}\ndisplay_name={}\nappearance_id={}\nzone_id={}\nlevel={}\ncultivation={}\ngold={}\nhp={}\nqi={}\nx={:.3}\ny={:.3}\nz={:.3}\nkills={}\nboss_kills={}\n",
            escape_val(&self.account),
            escape_val(&self.display_name),
            self.appearance_id,
            self.zone_id,
            self.level,
            self.cultivation,
            self.gold,
            self.hp,
            self.qi,
            clean_f32(self.x),
            clean_f32(self.y),
            clean_f32(self.z),
            self.kills,
            self.boss_kills,
        )
    }

    pub fn parse_kv(raw: &str) -> Result<Self, String> {
        let mut schema = 0u32;
        let mut account = String::new();
        let mut display_name = String::new();
        let mut appearance_id = 0u8;
        let mut zone_id = 0u8;
        let mut level = 1u16;
        let mut cultivation = 0u32;
        let mut gold = 0u32;
        let mut hp = 120i32;
        let mut qi = 45i32;
        let mut x = 0.0f32;
        let mut y = 0.0f32;
        let mut z = 6.0f32;
        let mut kills = 0u32;
        let mut boss_kills = 0u32;

        for line in raw.lines() {
            let line = line.trim();
            if line.is_empty() {
                continue;
            }
            let (k, v) = line.split_once('=').ok_or("malformed line")?;
            match k {
                "schema" => schema = v.parse().map_err(|_| "bad schema")?,
                "account" => account = v.to_string(),
                "display_name" => display_name = v.to_string(),
                "appearance_id" => appearance_id = v.parse().map_err(|_| "bad appearance_id")?,
                "zone_id" => zone_id = v.parse().map_err(|_| "bad zone_id")?,
                "level" => level = v.parse().map_err(|_| "bad level")?,
                "cultivation" => cultivation = v.parse().map_err(|_| "bad cultivation")?,
                "gold" => gold = v.parse().map_err(|_| "bad gold")?,
                "hp" => hp = v.parse().map_err(|_| "bad hp")?,
                "qi" => qi = v.parse().map_err(|_| "bad qi")?,
                "x" => x = parse_finite_f32(v)?,
                "y" => y = parse_finite_f32(v)?,
                "z" => z = parse_finite_f32(v)?,
                "kills" => kills = v.parse().map_err(|_| "bad kills")?,
                "boss_kills" => boss_kills = v.parse().map_err(|_| "bad boss_kills")?,
                _ => {}
            }
        }
        if schema != 1 || account.is_empty() || level == 0 {
            return Err("invalid schema or empty account".into());
        }
        Ok(Self {
            account,
            display_name,
            appearance_id: appearance_id.min(2),
            zone_id: zone_id.min(2),
            level,
            cultivation,
            gold,
            hp: hp.max(1),
            qi: qi.max(0),
            x,
            y,
            z,
            kills,
            boss_kills,
        })
    }
}

fn clean_f32(v: f32) -> f32 {
    if v.is_finite() { v } else { 0.0 }
}

fn parse_finite_f32(s: &str) -> Result<f32, String> {
    let v: f32 = s.parse().map_err(|_| "bad f32")?;
    if !v.is_finite() {
        return Err("non-finite f32".into());
    }
    Ok(v)
}

fn escape_val(s: &str) -> String {
    s.chars().filter(|&c| c != '\n' && c != '\r').collect()
}

pub fn sanitize_account(raw: &str) -> String {
    let cleaned: String = raw
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-')
        .take(32)
        .collect();
    if cleaned.is_empty() {
        "guest".to_string()
    } else {
        cleaned.to_ascii_lowercase()
    }
}

pub struct PersistenceStore {
    root: PathBuf,
}

impl PersistenceStore {
    pub fn new(root: impl AsRef<Path>) -> Self {
        let p = root.as_ref().to_path_buf();
        let _ = fs::create_dir_all(&p);
        Self { root: p }
    }

    fn paths(&self, account: &str) -> (PathBuf, PathBuf, PathBuf) {
        let acc = sanitize_account(account);
        (
            self.root.join(format!("{acc}.sav")),
            self.root.join(format!("{acc}.sav.tmp")),
            self.root.join(format!("{acc}.sav.bak")),
        )
    }

    /// Atomic save: write .tmp -> readback & validate -> move old live to .bak -> rename .tmp to live.
    pub fn save_atomic(&self, rec: &PlayerSaveRecord) -> Result<(), String> {
        let _ = fs::create_dir_all(&self.root);
        let (live, tmp, bak) = self.paths(&rec.account);
        let body = rec.serialize_kv();
        fs::write(&tmp, &body).map_err(|e| format!("write tmp failed: {e}"))?;
        let verify_raw = fs::read_to_string(&tmp).map_err(|e| format!("readback tmp failed: {e}"))?;
        PlayerSaveRecord::parse_kv(&verify_raw)?;
        // Only rotate live -> .bak when existing live file itself validates cleanly (S-INV-2),
        // preventing an already-corrupted live save from overwriting the last known-good backup.
        if live.exists() {
            if let Ok(live_raw) = fs::read_to_string(&live) {
                if PlayerSaveRecord::parse_kv(&live_raw).is_ok() {
                    let _ = fs::copy(&live, &bak);
                }
            }
            let _ = fs::remove_file(&live);
        }
        fs::rename(&tmp, &live).map_err(|e| format!("rename tmp->live failed: {e}"))?;
        Ok(())
    }

    /// Loads live save; falls back to `.bak` ONLY if `.bak` validates cleanly (S-INV-1).
    pub fn load_or_recover(&self, account: &str) -> (Option<PlayerSaveRecord>, bool) {
        let (live, _tmp, bak) = self.paths(account);
        if let Ok(raw) = fs::read_to_string(&live) {
            if let Ok(rec) = PlayerSaveRecord::parse_kv(&raw) {
                return (Some(rec), false);
            }
        }
        if let Ok(raw) = fs::read_to_string(&bak) {
            if let Ok(rec) = PlayerSaveRecord::parse_kv(&raw) {
                return (Some(rec), true);
            }
        }
        (None, false)
    }
}
