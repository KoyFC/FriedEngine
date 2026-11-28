package fried.scene;

// Which of the two screens of a console that has two, the DS and the 3DS, something is drawn on. A platform with one screen has only the top.
enum abstract Screen(Int) {
	var Top = 0;
	var Bottom = 1;
}
