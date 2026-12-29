package fried.audio;

import fried.Log;
import fried.NativeError;

// Named only by Application, and only while the audio module is on, so a build without it refers to nothing of the mixer.
@:dox(hide)
class AudioDevice {
	public static function open():Void {
		if (AudioDeviceNative.open() == 0) {
			return;
		}
		Log.warn(NativeError.describe("No audio device, running without sound"));
		if (AudioDeviceNative.openSilent() != 0) {
			throw NativeError.describe("Failed to initialize audio");
		}
	}

	public static function close():Void {
		AudioDeviceNative.close();
	}
}

@:include("audio/device.h")
private extern class AudioDeviceNative {
	@:native("fried_audio_open_device")
	static function open():Int;

	@:native("fried_audio_open_silent")
	static function openSilent():Int;

	@:native("fried_audio_close")
	static function close():Void;
}
