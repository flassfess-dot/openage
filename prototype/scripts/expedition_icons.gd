extends RefCounted

const ABILITIES := {
	"scout": preload("res://assets/expedition/hero_icons/scout.png"),
	"medic": preload("res://assets/expedition/hero_icons/medic.png"),
	"captain": preload("res://assets/expedition/hero_icons/captain.png"),
}
const INVENTORY := preload("res://assets/expedition/hero_icons/inventory.png")
const PICKUP := preload("res://assets/expedition/hero_icons/pickup.png")
const ITEMS := {
	"point": preload("res://assets/expedition/hero_icons/point.png"),
	"iron": preload("res://assets/expedition/hero_icons/iron.png"),
	"shield": preload("res://assets/expedition/hero_icons/shield.png"),
	"scales": preload("res://assets/expedition/hero_icons/scales.png"),
	"seal": preload("res://assets/expedition/hero_icons/seal.png"),
	"fibula": preload("res://assets/expedition/hero_icons/fibula.png"),
	"balm": preload("res://assets/expedition/hero_icons/balm.png"),
	"incense": preload("res://assets/expedition/hero_icons/incense.png"),
}
const PORTRAITS := preload("res://assets/expedition/hero_icons/portraits_by_player.png")
# Rows follow RoR unit icon IDs (archer, swordsman, priest). Columns follow player colours 1–8.
const PORTRAIT_ROWS := {6: 0, 4: 1, 1: 2}
const CELL := 50
static var frames := {}

static func portrait(registry, unit_icon: int, team: int) -> Texture2D:
	if not PORTRAIT_ROWS.has(unit_icon): return registry.texture("unit", unit_icon, team)
	var colour: int = registry.player_palette.color_index(team) if registry.player_palette != null and team > 0 else 1
	var cell := Vector2i(colour - 1, PORTRAIT_ROWS[unit_icon])
	if not frames.has(cell):
		var frame := AtlasTexture.new()
		frame.atlas = PORTRAITS
		frame.region = Rect2(Vector2(cell * CELL), Vector2(CELL, CELL))
		frame.filter_clip = true
		frames[cell] = frame
	return frames[cell]
