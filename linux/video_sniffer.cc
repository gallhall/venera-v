#include "video_sniffer.h"

#include <gtk/gtk.h>
#include <webkit2/webkit2.h>

#include <cstdint>
#include <cstring>
#include <map>
#include <memory>
#include <vector>

namespace {

constexpr char kChannel[] = "venera/linux_video_sniffer";
constexpr char kPageData[] = "venera-sniff-page";
constexpr char kLastRequest[] = "venera-sniff-request";
// G_CONNECT_DEFAULT is only available starting with GLib 2.74.
constexpr auto kDefaultSignalFlags = static_cast<GConnectFlags>(0);

struct Page {
  Page(FlMethodChannel* channel, int64_t job) : job(job) {
    g_weak_ref_init(&this->channel, G_OBJECT(channel));
  }
  ~Page() { g_weak_ref_clear(&channel); }

  GWeakRef channel;
  int64_t job;
};

struct Session {
  Session() : context(webkit_web_context_new_ephemeral()) {}
  ~Session() {
    for (auto* window : windows) {
      gtk_widget_destroy(window);
      g_object_unref(window);
    }
    g_object_unref(context);
  }

  WebKitWebContext* context;
  std::vector<GtkWidget*> windows;
};

using Sessions = std::map<int64_t, std::unique_ptr<Session>>;

const char* string_arg(FlValue* args, const char* key) {
  auto* value = fl_value_lookup_string(args, key);
  return value != nullptr && fl_value_get_type(value) == FL_VALUE_TYPE_STRING
             ? fl_value_get_string(value)
             : nullptr;
}

void add_string(FlValue* map, const char* key, const char* value) {
  if (value != nullptr) {
    fl_value_set_string_take(map, key, fl_value_new_string(value));
  }
}

void emit(WebKitWebView* view, const char* method, FlValue* event) {
  auto* page = static_cast<Page*>(
      g_object_get_data(G_OBJECT(view), kPageData));
  if (page == nullptr) return;
  g_autoptr(FlMethodChannel) channel =
      FL_METHOD_CHANNEL(g_weak_ref_get(&page->channel));
  if (channel == nullptr) return;
  fl_value_set_string_take(event, "job", fl_value_new_int(page->job));
  add_string(event, "userAgent",
             webkit_settings_get_user_agent(webkit_web_view_get_settings(view)));
  fl_method_channel_invoke_method(channel, method, event, nullptr, nullptr,
                                  nullptr);
}

void on_script_message(WebKitUserContentManager*, WebKitJavascriptResult* result,
                       WebKitWebView* view) {
  auto* value = webkit_javascript_result_get_js_value(result);
  if (!jsc_value_is_string(value)) return;
  g_autofree char* json = jsc_value_to_string(value);
  if (json == nullptr || strlen(json) > 32768) return;
  g_autoptr(FlValue) event = fl_value_new_map();
  add_string(event, "json", json);
  emit(view, "script", event);
}

void remember_request(WebKitWebResource* resource, WebKitURIRequest* request) {
  g_object_set_data_full(G_OBJECT(resource), kLastRequest, g_object_ref(request),
                         g_object_unref);
}

void on_sent_request(WebKitWebResource* resource, WebKitURIRequest* request,
                     WebKitURIResponse*, WebKitWebView*) {
  remember_request(resource, request);
}

void on_resource_response(WebKitWebResource* resource, GParamSpec*,
                          WebKitWebView* view) {
  auto* response = webkit_web_resource_get_response(resource);
  if (response == nullptr || webkit_uri_response_get_status_code(response) >= 400)
    return;
  auto* request = static_cast<WebKitURIRequest*>(
      g_object_get_data(G_OBJECT(resource), kLastRequest));
  const char* url = webkit_uri_response_get_uri(response);
  if (url == nullptr) return;

  g_autoptr(FlValue) event = fl_value_new_map();
  add_string(event, "url", url);
  add_string(event, "frameUrl", webkit_web_view_get_uri(view));
  add_string(event, "mime", webkit_uri_response_get_mime_type(response));
  if (request != nullptr && g_strcmp0(url, webkit_uri_request_get_uri(request)) == 0) {
    if (auto* actual = webkit_uri_request_get_http_headers(request)) {
      g_autoptr(FlValue) headers = fl_value_new_map();
      for (const char* name : {"Referer", "Origin", "User-Agent", "Cookie"}) {
        add_string(headers, name, soup_message_headers_get_one(actual, name));
      }
      fl_value_set_string(event, "headers", headers);
    }
  }
  emit(view, "resource", event);
}

void on_resource_started(WebKitWebView* view, WebKitWebResource* resource,
                         WebKitURIRequest* request, gpointer) {
  remember_request(resource, request);
  g_signal_connect_object(resource, "sent-request", G_CALLBACK(on_sent_request),
                          view, kDefaultSignalFlags);
  g_signal_connect_object(resource, "notify::response",
                          G_CALLBACK(on_resource_response), view,
                          kDefaultSignalFlags);
}

void on_load_changed(WebKitWebView* view, WebKitLoadEvent event, gpointer) {
  if (event != WEBKIT_LOAD_FINISHED) return;
  const auto* script = static_cast<const char*>(
      g_object_get_data(G_OBJECT(view), "venera-page-script"));
  if (script != nullptr && *script != '\0') {
    webkit_web_view_evaluate_javascript(view, script, -1, nullptr, nullptr,
                                        nullptr, nullptr, nullptr);
  }
}

void on_cookie_added(GObject* manager, GAsyncResult* result, gpointer data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  g_autoptr(GError) error = nullptr;
  if (!webkit_cookie_manager_add_cookie_finish(WEBKIT_COOKIE_MANAGER(manager),
                                               result, &error)) {
    fl_method_call_respond_error(call, "cookie_failed",
                                 error ? error->message : "Could not add cookie",
                                 nullptr, nullptr);
    return;
  }
  fl_method_call_respond_success(call, nullptr, nullptr);
}

void on_cookies(GObject* manager, GAsyncResult* result, gpointer data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  g_autoptr(GError) error = nullptr;
  auto* cookies = webkit_cookie_manager_get_cookies_finish(
      WEBKIT_COOKIE_MANAGER(manager), result, &error);
  auto* text = g_string_new("");
  for (auto* item = cookies; item != nullptr; item = item->next) {
    auto* cookie = static_cast<SoupCookie*>(item->data);
    if (text->len > 0) g_string_append(text, "; ");
    g_string_append_printf(text, "%s=%s", soup_cookie_get_name(cookie),
                           soup_cookie_get_value(cookie));
  }
  g_autoptr(FlValue) value = fl_value_new_string(text->str);
  g_string_free(text, TRUE);
  g_list_free_full(cookies, reinterpret_cast<GDestroyNotify>(soup_cookie_free));
  fl_method_call_respond_success(call, value, nullptr);
}

void open_page(FlMethodChannel* channel, Session& session, int64_t id,
               FlValue* args) {
  g_autoptr(WebKitUserContentManager) manager = webkit_user_content_manager_new();
  auto* view = WEBKIT_WEB_VIEW(g_object_new(
      WEBKIT_TYPE_WEB_VIEW, "web-context", session.context,
      "user-content-manager", manager, nullptr));
  g_object_set_data_full(G_OBJECT(view), kPageData, new Page(channel, id),
                         [](gpointer page) { delete static_cast<Page*>(page); });
  g_object_set_data_full(G_OBJECT(view), "venera-page-script",
                         g_strdup(string_arg(args, "script")), g_free);
  g_signal_connect_object(manager, "script-message-received::veneraSniff",
                          G_CALLBACK(on_script_message), view, kDefaultSignalFlags);
  webkit_user_content_manager_register_script_message_handler(manager, "veneraSniff");
  auto* bridge = webkit_user_script_new(
      string_arg(args, "frameScript"), WEBKIT_USER_CONTENT_INJECT_ALL_FRAMES,
      WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_START, nullptr, nullptr);
  webkit_user_content_manager_add_script(manager, bridge);
  webkit_user_script_unref(bridge);
  g_signal_connect(view, "resource-load-started", G_CALLBACK(on_resource_started),
                   nullptr);
  g_signal_connect(view, "load-changed", G_CALLBACK(on_load_changed), nullptr);

  auto* settings = webkit_web_view_get_settings(view);
  // Report requests from an offscreen view without starting a second GPU
  // compositor beside Flutter's. Some X11 and virtual displays lack DRI3.
  webkit_settings_set_hardware_acceleration_policy(
      settings, WEBKIT_HARDWARE_ACCELERATION_POLICY_NEVER);
  webkit_settings_set_media_playback_requires_user_gesture(settings, FALSE);
  const char* user_agent = string_arg(args, "userAgent");
  if (user_agent != nullptr) webkit_settings_set_user_agent(settings, user_agent);

  auto* window = gtk_offscreen_window_new();
  g_object_ref_sink(window);
  gtk_window_set_default_size(GTK_WINDOW(window), 800, 600);
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));
  gtk_widget_show_all(window);
  session.windows.push_back(window);

  g_autoptr(WebKitURIRequest) request =
      webkit_uri_request_new(string_arg(args, "url"));
  auto* headers = fl_value_lookup_string(args, "headers");
  auto* request_headers = webkit_uri_request_get_http_headers(request);
  if (headers != nullptr && fl_value_get_type(headers) == FL_VALUE_TYPE_MAP &&
      request_headers != nullptr) {
    for (size_t i = 0; i < fl_value_get_length(headers); i++) {
      auto* name = fl_value_get_map_key(headers, i);
      auto* value = fl_value_get_map_value(headers, i);
      if (fl_value_get_type(name) == FL_VALUE_TYPE_STRING &&
          fl_value_get_type(value) == FL_VALUE_TYPE_STRING) {
        soup_message_headers_replace(request_headers, fl_value_get_string(name),
                                     fl_value_get_string(value));
      }
    }
  }
  webkit_web_view_load_request(view, request);
}

void handle_call(FlMethodChannel* channel, FlMethodCall* call, gpointer data) {
  auto& sessions = *static_cast<Sessions*>(data);
  auto* args = fl_method_call_get_args(call);
  auto* job = args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP
                  ? fl_value_lookup_string(args, "job")
                  : nullptr;
  if (job == nullptr || fl_value_get_type(job) != FL_VALUE_TYPE_INT) {
    fl_method_call_respond_error(call, "bad_args", "Missing sniff session",
                                 nullptr, nullptr);
    return;
  }
  const auto id = fl_value_get_int(job);
  const auto* method = fl_method_call_get_name(call);
  if (strcmp(method, "close") == 0) {
    sessions.erase(id);
    fl_method_call_respond_success(call, nullptr, nullptr);
  } else if (strcmp(method, "open") == 0) {
    if (string_arg(args, "url") == nullptr ||
        string_arg(args, "frameScript") == nullptr) {
      fl_method_call_respond_error(call, "bad_args", "Missing page URL or script",
                                   nullptr, nullptr);
      return;
    }
    auto& session = sessions[id];
    if (!session) session = std::make_unique<Session>();
    open_page(channel, *session, id, args);
    fl_method_call_respond_success(call, nullptr, nullptr);
  } else if (strcmp(method, "setCookie") == 0) {
    const char* url = string_arg(args, "url");
    const char* name = string_arg(args, "name");
    const char* value = string_arg(args, "value");
    g_autoptr(GUri) uri = url == nullptr ? nullptr : g_uri_parse(url, G_URI_FLAGS_NONE, nullptr);
    const char* host = uri == nullptr ? nullptr : g_uri_get_host(uri);
    const char* scheme = uri == nullptr ? nullptr : g_uri_get_scheme(uri);
    if (host == nullptr || *host == '\0' || name == nullptr || *name == '\0' ||
        value == nullptr || (g_strcmp0(scheme, "http") != 0 &&
                             g_strcmp0(scheme, "https") != 0)) {
      fl_method_call_respond_error(call, "bad_args", "Invalid cookie or page URL",
                                   nullptr, nullptr);
      return;
    }
    auto& session = sessions[id];
    if (!session) session = std::make_unique<Session>();
    auto* manager = webkit_web_context_get_cookie_manager(session->context);
    g_autoptr(SoupCookie) cookie = soup_cookie_new(name, value, host, "/", -1);
    if (cookie == nullptr) {
      fl_method_call_respond_error(call, "bad_args", "Invalid cookie", nullptr,
                                   nullptr);
      return;
    }
    soup_cookie_set_secure(cookie, g_strcmp0(scheme, "https") == 0);
    webkit_cookie_manager_add_cookie(manager, cookie, nullptr, on_cookie_added,
                                      g_object_ref(call));
  } else if (strcmp(method, "cookies") == 0) {
    auto session = sessions.find(id);
    const char* url = string_arg(args, "url");
    if (session == sessions.end() || url == nullptr) {
      fl_method_call_respond_success(call, nullptr, nullptr);
      return;
    }
    auto* manager = webkit_web_context_get_cookie_manager(session->second->context);
    webkit_cookie_manager_get_cookies(manager, url, nullptr, on_cookies,
                                      g_object_ref(call));
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}

}  // namespace

FlMethodChannel* create_video_sniffer_channel(FlBinaryMessenger* messenger) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  auto* channel = fl_method_channel_new(messenger, kChannel, FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      channel, handle_call, new Sessions,
      [](gpointer sessions) { delete static_cast<Sessions*>(sessions); });
  return channel;
}
