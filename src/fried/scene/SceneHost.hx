package fried.scene;

import fried.Application;
import fried.FrameHost;

// The part of the loop that scenes need. It is installed by the first scene made or registered, so a program without scenes does not generate them.
@:allow(fried.scene)
class SceneHost implements FrameHost {
	static function install():Void {
		if (Application.host == null) {
			Application.host = new SceneHost();
		}
	}

	function new() {}

	public function beginFrame():Void {
		SceneManager.applyPendingLoad();
	}

	public function afterDraw():Void {
		TransformStore2D.collect();
	}

	public function shutdown():Void {
		SceneManager.unloadActive();
		SceneManager.unloadAutoloads();
	}
}
