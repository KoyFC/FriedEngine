package fried.physics3d;

import fried.Application;
import fried.scene.PlatformList;
import fried.scene.Scene;

// The 3D physics world of a scene, made when the first body or collider asks for it: a jolt one on the platforms the project runs on jolt, and the kinematic one everywhere else.
@:allow(fried.navigation3d)
class Physics3DBackend {
	public static function of(scene:Scene):Null<PhysicsBackend3D> {
		if (scene == null) {
			return null;
		}
		var found = scene.findStepper(PhysicsBackend3D);
		if (found == null) {
			found = usesJolt() ? JoltFactory.make() : null;
			if (found == null) {
				found = new Kinematic3DWorld();
			}
			scene.addStepper(found);
		}
		return found;
	}

	static function usesJolt():Bool {
		var platform = PlatformList.previewed == "" ? Application.platformName : PlatformList.previewed;
		for (entry in Modules.backendsByPlatform()) {
			if (entry.platform == platform && entry.module == "physics3d") {
				return entry.backend == "jolt";
			}
		}
		return false;
	}
}
