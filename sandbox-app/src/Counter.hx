@:include("counter.h")
extern class Counter {
	@:native("sandbox_counter_next")
	static function next(count:Int):Int;
}
