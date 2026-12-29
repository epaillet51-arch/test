// How far waves run up the beach. Shared by the water and the sand, so that the
// edge of the sea is one moving line.

// 0..1, slow, and different from beach to beach.
float swash(vec2 p, float time) {
	return 0.5 + 0.5 * sin(time * 0.8 + sin(p.x * 0.05) * 1.6 + sin(p.y * 0.043) * 1.6);
}

// Height that the film of water reaches on the sand.
float swash_height(vec2 p, float time) {
	return 0.05 + 0.27 * swash(p, time);
}
