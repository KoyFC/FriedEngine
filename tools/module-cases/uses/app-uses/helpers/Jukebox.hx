package helpers;

class Jukebox {
	public static function stop():Void {
		fried.audio.Music.volume = 0;
	}
}
