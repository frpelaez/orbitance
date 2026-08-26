package main

import "core:fmt"
import "core:strings"
import rl "vendor:raylib"

Asset_Store :: struct {
	satellite_model:  rl.Model,
	satellite_loaded: bool,
}

asset_store_load :: proc(store: ^Asset_Store, satellite_model_path: string) {
	path := strings.clone_to_cstring(satellite_model_path, context.temp_allocator)
	store.satellite_model = rl.LoadModel(path)
	store.satellite_loaded = true
	fmt.printfln("Assets: loaded satellite model from {}", satellite_model_path)
}

asset_store_unload :: proc(store: ^Asset_Store) {
	if store.satellite_loaded {
		rl.UnloadModel(store.satellite_model)
		store.satellite_loaded = false
	}
}

main :: proc() {
	screen_width :: i32(1920)
	screen_height :: screen_width * 9 / 16

	rl.SetConfigFlags({.VSYNC_HINT})

	rl.InitWindow(screen_width, screen_height, "Orbitance - 3D Space Sandbox")
	defer rl.CloseWindow()

	rl.SetTargetFPS(144)

	assets := Asset_Store{}
	asset_store_load(&assets, "assets/satellite/10477_Satellite_v1_L3.obj")
	defer asset_store_unload(&assets)

	world := new(World)
	defer free(world)

	cc := camera_controller_make()
	editor := editor_make()

	// load base scene (Sun + Earth)
	if !scene_load(world, "scenes/scene.json") {
		panic("something went wrong while trying to load the scene")
	}

	// load galileo constellation
	if n, ok := constellation_load(world, "scenes/galileo.json"); ok {
		fmt.printfln("Galileo: {} active satellites", n)
	}

	// setup orbit for the corresponding entities
	world_init(world)

	for !rl.WindowShouldClose() {
		dt := rl.GetFrameTime()

		// inputs
		input_camera(&cc, world, &editor)
		input_editor(&editor, world)

		// updates
		world_update(world, dt)
		camera_update(&cc, world)
		editor_update(&editor, world)

		// drawing
		rl.BeginDrawing()
		rl.ClearBackground({15, 15, 35, 255})

		// 3d
		rl.BeginMode3D(cc.cam)
		draw_grid()
		trail_draw_system(world)
		render_system(world, &assets)
		editor_draw_selection(&editor, world)
		rl.EndMode3D()

		// 2d
		rl.DrawFPS(rl.GetScreenWidth() - 80, 10)
		editor_draw_ui(&editor, world, &cc)

		rl.EndDrawing()

		free_all(context.temp_allocator)
	}

	scene_save(world, "screnes/scene.json")
}

draw_grid :: proc() {
	grid_size: i32 = 60
	spacing: f32 = 2.0
	half_size := f32(grid_size) * spacing / 2.0
	grid_color: rl.Color = {40, 40, 80, 255}

	for i in 0 ..< grid_size {
		x := -half_size + f32(i) * spacing
		rl.DrawLine3D({x, 0, -half_size}, {x, 0, half_size}, grid_color)
	}

	for i in 0 ..< grid_size {
		z := -half_size + f32(i) * spacing
		rl.DrawLine3D({-half_size, 0, z}, {half_size, 0, z}, grid_color)
	}
}
