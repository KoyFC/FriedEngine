package fried;

import fried.graphics.Renderer;
import fried.scene.Scene;
import fried.scene.Screen;
import fried.scene.SceneLayer;
import fried.scene.SceneManager;
import fried.scene.serialization.LoadContext;
import fried.scene.GameObject;
import fried.scene.serialization.ComponentDiscovery;
import fried.scene.serialization.ComponentRegistry;
import fried.scene.serialization.SceneLoader;

// Starts a game the way the editor describes it: a window and a renderer from project.fried, the game's nodes and scene files registered, and the scene the project names opened. A game's own code is its nodes and, if it needs one, a Game.
class Bootstrap {
	public static var window(get, never):Window;
	public static var renderer(get, never):Renderer;

	// The renderer of the bottom screen of a console with two, made the first time something needs it, or null where the platform has one screen.
	public static function bottomRenderer():Null<Renderer> {
		return MainWindow.bottomRenderer();
	}

	static function get_window():Window {
		return MainWindow.window;
	}

	static function get_renderer():Renderer {
		return MainWindow.renderer;
	}

	#if fried_editor
	// The scene to open instead of the one project.fried names, which is how the editor starts a game from the scene it is showing.
	public static var startSceneOverride:String;

	// Told how the game goes, which is how the editor's play mode watches it.
	public static var observer:fried.editor.BootObserver;

	// The size of the window instead of the display's own, which is how the editor's play mode draws the game at the screen of the platform it previews. Zero keeps the display's.
	public static var windowWidthOverride:Int = 0;
	public static var windowHeightOverride:Int = 0;
	#end

	// An autoload is the name of a component class, which becomes a scene holding one object with that component and the class's name as its id, or else the name of a scene file.
	static function loadAutoload(name:String):Scene {
		var type = ComponentRegistry.get(name);
		if (type == null) {
			return SceneLoader.loadNamed(name, renderer);
		}
		var scene = new Scene(name);
		var object = new GameObject(name);
		object.id = name;
		object.addComponent(type.create({}, new LoadContext(renderer)));
		scene.add(object);
		return scene;
	}

	public static function run():Void {
		Application.init();
		#if fried_editor
		MainWindow.open(windowWidthOverride, windowHeightOverride);
		#else
		MainWindow.open();
		#end
		Time.setFixedRate(Project.physicsRate());

		ComponentDiscovery.register();
		var scenes = Project.sceneNames();
		for (name in scenes) {
			SceneManager.register(name, function(context) {
				var scene = SceneLoader.loadNamed(name, renderer);
				context.pushLayer(renderer, new SceneLayer(scene));
				if (scene.usesScreen(Screen.Bottom)) {
					var bottomScreen = bottomRenderer();
					if (bottomScreen != null) {
						context.pushLayer(bottomScreen, new SceneLayer(scene, scene.name + " bottom", Screen.Bottom));
					}
				}
				context.onUnload(scene.destroy);
				#if fried_editor
				if (observer != null) {
					observer.sceneLoaded(context, scene);
				}
				#end
			});
		}
		Project.loadInputMaps();
		for (name in Project.autoloadNames()) {
			SceneManager.addAutoload(name, renderer, loadAutoload(name));
		}
		#if fried_editor
		if (observer != null) {
			observer.start();
		}
		#end

		var first = Project.startScene();
		if (first == "" && scenes.length > 0) {
			first = scenes[0];
		}
		#if fried_editor
		if (startSceneOverride != null) {
			first = startSceneOverride;
		}
		#end
		if (first != "") {
			SceneManager.load(first);
		}

		Application.run(function(delta) {
			#if fried_editor
			if (observer != null) {
				observer.update(delta);
			}
			#end
		});

		#if fried_editor
		if (observer != null) {
			observer.shutdown();
		}
		#end
		SceneManager.unloadActive();
		SceneManager.unloadAutoloads();
		MainWindow.close();
		Application.shutdown();
	}
}
