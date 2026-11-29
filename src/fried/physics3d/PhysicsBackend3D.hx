package fried.physics3d;

import fried.scene.SceneStepper;

// What a scene's 3D physics world gives the components, whichever backend of the physics3d module the platform runs. The world is stepped with the scene and answers the queries of Physics3D.
interface PhysicsBackend3D extends SceneStepper {
	function addBody(body:Body3D):Void;
	function removeBody(body:Body3D):Void;
	function addCollider(collider:Collider3D):Void;
	function removeCollider(collider:Collider3D):Void;
	function rebuildCollider(collider:Collider3D):Void;
	function raycast(originX:Float, originY:Float, originZ:Float, directionX:Float, directionY:Float, directionZ:Float, maxDistance:Float):Null<RaycastHit3D>;
	function overlapBox(minX:Float, minY:Float, minZ:Float, maxX:Float, maxY:Float, maxZ:Float, out:Array<Collider3D>):Int;
}
