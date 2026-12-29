package fried;

// Work that runs at fixed points of Application's loop without Application naming who does it.
interface FrameHost {
	function beginFrame():Void;
	function afterDraw():Void;
	function shutdown():Void;
}
