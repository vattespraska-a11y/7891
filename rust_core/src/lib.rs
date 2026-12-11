//! Native Rust GDExtension core for Shanhe Jianxing (Terrain/World math, NPC budget, Combat).

mod combat_engine;
mod world_kernel;

use godot::prelude::*;

struct ShanheExtension;

#[gdextension]
unsafe impl ExtensionLibrary for ShanheExtension {}
