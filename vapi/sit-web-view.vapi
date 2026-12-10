[CCode (cprefix = "Sit", lower_case_cprefix = "sit_")]
namespace Sit {
	[CCode (cheader_filename = "sit/sitwebview.h", instance_pos = 0)]
	public delegate void WebViewPrintDone (bool printed);
	[CCode (cheader_filename = "sit/sitwebview.h")]
	public delegate void WebViewRuleSetDone (bool compiled, GLib.Error? error);
	[CCode (cheader_filename = "sit/sitwebview.h", type_id = "sit_web_view_get_type ()")]
	public class WebView : Sit.Widget {
		[CCode (has_construct_function = false, type = "SitWidget*")]
		public WebView ();
		[CCode (has_construct_function = false, type = "SitWidget*")]
		public WebView.with_web_view (WebKit.WebView web_view);
		[CCode (has_construct_function = false, type = "SitWidget*")]
		public WebView.for_web_app (string app_id);
		public static unowned WPE.Display get_display ();
		public unowned WebKit.WebView get_web_view ();
		public void load_uri (string uri);
		public void set_transparent (bool transparent);
		public bool get_transparent ();
		public unowned Sit.Texture? get_frame ();
		public static Sit.Texture? texture_from_icons (WebKit.ImageList? icons);
		public static Sit.Texture texture_from_image (WebKit.Image image);
		public bool show_devtools ();
		public void translate ();
		public void set_passwords (bool enabled);
		public bool get_passwords ();
		public string install_web_app (string name) throws GLib.Error;
		public void print (Sit.Window? parent, Sit.PrintSettings? settings, Sit.PageSetup? page_setup, bool dialog, [CCode (scope = "async")] Sit.WebViewPrintDone? done);
		public static bool install_rule_set (string id, string rules, [CCode (scope = "async")] Sit.WebViewRuleSetDone? done) throws GLib.Error;
		public static void remove_rule_set (string id);
		public static string install_extension (string path) throws GLib.Error;
		public static void remove_extension (string id);
		[CCode (array_length = false, array_null_terminated = true)]
		public static string[] list_extensions ();
		public static string? get_extension_action (string id);
		public static void click_extension_action (string id);
		public static void set_extension_host (Sit.WebExtensionHost? host);
		public void set_tab (bool tab);
		public bool get_tab ();
		public int get_tab_id ();
	}
	[CCode (cheader_filename = "sit/sitwebview.h", has_target = false)]
	public delegate unowned Sit.WebView? WebExtensionOpenTab (string uri, bool active, void* user_data);
	[CCode (cheader_filename = "sit/sitwebview.h", has_target = false)]
	public delegate void WebExtensionTabCall (Sit.WebView view, void* user_data);
	[CCode (cheader_filename = "sit/sitwebview.h", has_target = false)]
	public delegate void WebExtensionIdCall (string id, void* user_data);
	[CCode (cheader_filename = "sit/sitwebview.h", cname = "SitWebExtensionHost", has_type_id = false)]
	public struct WebExtensionHost {
		public Sit.WebExtensionOpenTab open_tab;
		public Sit.WebExtensionTabCall close_tab;
		public Sit.WebExtensionTabCall activate_tab;
		public Sit.WebExtensionIdCall action_changed;
		public Sit.WebExtensionIdCall open_popup;
		public void* user_data;
	}
}
