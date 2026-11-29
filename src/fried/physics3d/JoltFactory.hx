package fried.physics3d;

import haxe.macro.Expr;

class JoltFactory {
	// Makes the jolt world only in a build that some platform runs on jolt, which is the only one that has its class.
	public static macro function make():Expr {
		return Modules.isInBuild("physics3d", "jolt") ? macro new fried.physics3d.JoltWorld() : macro null;
	}
}
