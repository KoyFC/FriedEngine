package fried.scene;

// What draws a scene's meshes, which a scene has once it holds one, so a game with none builds no mesh code. It takes components and not their classes, which keeps a class a game never makes out of the build.
interface MeshDrawer {
	function draw(camera:Component, lights:Array<Component>, meshes:Array<Component>, width:Float, height:Float):Void;
}
