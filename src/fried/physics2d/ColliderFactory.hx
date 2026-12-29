package fried.physics2d;

import haxe.macro.Expr;
#if macro
import fried.Modules;
#end

class ColliderFactory {
	// Makes a box collider on a layer, for what has one without naming the class, which a build without 2D physics does not have. It is null where project.fried turns 2D physics off.
	public static macro function make(width:ExprOf<Single>, height:ExprOf<Single>, layer:ExprOf<Int>):Expr {
		return Modules.isOff("physics2d") ? macro null : macro {
			var collider = new fried.physics2d.Collider2D($width, $height);
			collider.collisionLayer = $layer;
			collider;
		};
	}
}
