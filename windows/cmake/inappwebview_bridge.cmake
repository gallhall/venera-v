# The pinned plugin's platform reply can outlive InAppWebView when the
# sniffer disposes a headless view. The view's delegate is the sole owner of
# its method channel. A weak reference lets the UI-thread reply check that the
# delegate still exists before using the captured InAppWebView pointer.
set(webview_plugin flutter_inappwebview_windows_plugin)
get_target_property(webview_source_dir ${webview_plugin} SOURCE_DIR)
get_target_property(webview_sources ${webview_plugin} SOURCES)
set(webview_source "in_app_webview/in_app_webview.cpp")
set(webview_original "${webview_source_dir}/${webview_source}")
set(webview_patched "${CMAKE_CURRENT_BINARY_DIR}/patched_webview/in_app_webview.cpp")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${webview_original}")

file(READ "${webview_original}" webview_code)
set(old_success [=[callback->defaultBehaviour = [this, callHandlerID](const std::optional<const flutter::EncodableValue*> response)
            {]=])
set(new_success [=[const auto channelAlive = std::weak_ptr{channelDelegate->channel};
          callback->defaultBehaviour = [this, callHandlerID, channelAlive](const std::optional<const flutter::EncodableValue*> response)
            {
              if (channelAlive.expired()) {
                return;
              }]=])
set(old_error [=[callback->error = [this, callHandlerID](const std::string& error_code, const std::string& error_message, const flutter::EncodableValue* error_details)
            {]=])
set(new_error [=[callback->error = [this, callHandlerID, channelAlive](const std::string& error_code, const std::string& error_message, const flutter::EncodableValue* error_details)
            {
              if (channelAlive.expired()) {
                return;
              }]=])
string(FIND "${webview_code}" "${old_success}" webview_success_at)
string(FIND "${webview_code}" "${old_error}" webview_error_at)
if(webview_success_at EQUAL -1 OR webview_error_at EQUAL -1 OR
    NOT webview_source IN_LIST webview_sources)
  message(FATAL_ERROR "Review the WebView bridge lifetime fix for this plugin version.")
endif()
string(REPLACE "${old_success}" "${new_success}" webview_code "${webview_code}")
string(REPLACE "${old_error}" "${new_error}" webview_code "${webview_code}")

# Compile the patched copy without writing into the user's shared Pub cache.
if(EXISTS "${webview_patched}")
  file(READ "${webview_patched}" webview_existing)
endif()
if(NOT webview_code STREQUAL webview_existing)
  file(WRITE "${webview_patched}" "${webview_code}")
endif()
list(REMOVE_ITEM webview_sources "${webview_source}")
list(APPEND webview_sources "${webview_patched}")
set_property(TARGET ${webview_plugin} PROPERTY SOURCES "${webview_sources}")
target_include_directories(${webview_plugin} PRIVATE "${webview_source_dir}/in_app_webview")
