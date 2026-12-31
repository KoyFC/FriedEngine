package fried.navigation3d;

import haxe.macro.Expr;

class NavigationFactory {
	// Makes the recast mesh only in a build that some platform runs on recast, which is the only one that has its class.
	public static macro function make():Expr {
		return Modules.isInBuild("navigation3d", "recast") ? macro new fried.navigation3d.RecastNavigation() : macro null;
	}
}
