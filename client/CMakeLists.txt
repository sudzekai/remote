cmake_minimum_required(VERSION 3.22)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/../api/VERSION")
file(STRINGS "../api/VERSION" REMOTE_VERSION LIMIT_COUNT 1)
project(Remote VERSION ${REMOTE_VERSION} LANGUAGES C CXX)
set(CMAKE_CXX_STANDARD 20)
find_package(Qt6 REQUIRED COMPONENTS Quick Network Multimedia)
if(POLICY CMP0135)
    cmake_policy(SET CMP0135 NEW)
endif()
include(FetchContent)
set(CMARK_SHARED OFF CACHE BOOL "" FORCE)
set(CMARK_TESTS OFF CACHE BOOL "" FORCE)
set(CMARK_STATIC ON CACHE BOOL "" FORCE)
FetchContent_Declare(cmark
    URL https://codeload.github.com/github/cmark-gfm/tar.gz/refs/tags/0.29.0.gfm.14
    URL_HASH SHA256=1c1acf50c5e9939e170b6e017ec06fcf94abeb383670b819d091a285b7ba11fe)
FetchContent_MakeAvailable(cmark)
qt_standard_project_setup()
add_library(ChatMarkdown STATIC chat/format.cpp markdown.cpp markdown.h chatview.cpp chatview.h)
target_include_directories(ChatMarkdown PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
target_compile_options(ChatMarkdown PRIVATE /utf-8)
target_compile_definitions(ChatMarkdown PRIVATE CMARK_GFM_STATIC_DEFINE CMARK_GFM_EXTENSIONS_STATIC_DEFINE NOMINMAX)
target_include_directories(ChatMarkdown PRIVATE ${cmark_SOURCE_DIR}/src ${cmark_SOURCE_DIR}/extensions ${cmark_BINARY_DIR}/src ${cmark_BINARY_DIR}/extensions)
target_link_libraries(ChatMarkdown PUBLIC Qt6::Quick PRIVATE libcmark-gfm-extensions_static libcmark-gfm_static)
qt_add_resources(ChatMarkdown dictionary PREFIX "/" FILES emoji.json)
add_executable(MarkdownTests EXCLUDE_FROM_ALL markdown_test.cpp)
target_compile_options(MarkdownTests PRIVATE /utf-8)
target_link_libraries(MarkdownTests PRIVATE ChatMarkdown)
enable_testing()
add_test(NAME Markdown COMMAND MarkdownTests)
add_executable(ChatScrollTests EXCLUDE_FROM_ALL chat_scroll_test.cpp)
target_compile_options(ChatScrollTests PRIVATE /utf-8)
target_link_libraries(ChatScrollTests PRIVATE ChatMarkdown)
add_test(NAME ChatScroll COMMAND ChatScrollTests)
set_tests_properties(ChatScroll PROPERTIES TIMEOUT 90 ENVIRONMENT "QSG_RENDER_LOOP=threaded")
set(BRIDGE_SOURCES
    app/bridge.cpp app/session.cpp app/accounts.cpp app/appearance.cpp
    app/audio.cpp app/video.cpp app/attachments.cpp)
set(BRIDGE_HEADERS
    app/crashes.h app/images.h app/transfers.h app/bridge.h app/rules.h rtc.h audio.h video.h posters.h capture.h tray.h loopback.h)
add_library(RemoteCore OBJECT ${BRIDGE_SOURCES} ${BRIDGE_HEADERS}
    app/rules.cpp capture.cpp update.h admin.h compat.h)

# Localized MSVC /showIncludes output can be missed by Ninja. All users of
# Bridge must rebuild together whenever its layout or embedded types change.
function(remote_dependencies source)
    set(headers ${ARGN})
    list(TRANSFORM headers PREPEND "${CMAKE_CURRENT_SOURCE_DIR}/")
    set_property(SOURCE ${source} APPEND PROPERTY OBJECT_DEPENDS "${headers}")
endfunction()
foreach(source IN LISTS BRIDGE_SOURCES)
    remote_dependencies(${source} ${BRIDGE_HEADERS})
endforeach()
foreach(source main.cpp tests/ui_test.cpp)
    remote_dependencies(${source} ${BRIDGE_HEADERS} app/window.h admin.h update.h compat.h chatview.h markdown.h)
endforeach()
remote_dependencies(app/rules.cpp app/rules.h)
remote_dependencies(app/session.cpp compat.h)
remote_dependencies(app/appearance.cpp theme.h markdown.h)
remote_dependencies(capture.cpp capture.h)
remote_dependencies(chatview.cpp chat/format.h chatview.h markdown.h)
remote_dependencies(chat/format.cpp chat/format.h markdown.h)
remote_dependencies(markdown.cpp markdown.h)
remote_dependencies(markdown_test.cpp chatview.h markdown.h)
remote_dependencies(chat_scroll_test.cpp chatview.h markdown.h)
target_compile_definitions(RemoteCore PUBLIC WINRT_NO_SOURCE_LOCATION REMOTE_VERSION="${PROJECT_VERSION}" REMOTE_VERSION_MAJOR=${PROJECT_VERSION_MAJOR} REMOTE_VERSION_MINOR=${PROJECT_VERSION_MINOR} REMOTE_VERSION_PATCH=${PROJECT_VERSION_PATCH})
set_property(SOURCE remote.rc PROPERTY OBJECT_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/remote.ico")
qt_add_resources(RemoteCore ui PREFIX "/" FILES Main.qml remote.png bootstrap-icons.ttf
    ui/controls/RemoteButton.qml
    ui/controls/Cover.qml
    ui/controls/CreatorMark.qml
    ui/controls/Field.qml
    ui/controls/DownloadState.qml
    ui/controls/HistoryPager.qml
    ui/controls/FileTile.qml
    ui/controls/LabelText.qml
    ui/controls/Level.qml
    ui/controls/MemberClick.qml
    ui/controls/Photo.qml
    ui/controls/Picker.qml
    ui/controls/RemoteCheck.qml
    ui/controls/Ring.qml
    ui/controls/ScreenLevel.qml
    ui/controls/ServerBadge.qml
    ui/controls/ServerHeader.qml
    ui/controls/SettingsButton.qml
    ui/controls/SnowCap.qml
    ui/controls/Snowfall.qml
    ui/controls/StatLine.qml
    ui/controls/ToolIcon.qml
    ui/controls/UpdateButton.qml
    ui/controls/VoiceState.qml
    ui/dialogs/AdminPanel.qml
    ui/dialogs/CameraDialog.qml
    ui/dialogs/DeleteDialog.qml
    ui/dialogs/FormatMenu.qml
    ui/dialogs/LimitDialog.qml
    ui/dialogs/MediaMenu.qml
    ui/dialogs/MediaViewer.qml
    ui/dialogs/MemberMenu.qml
    ui/dialogs/ProfileCard.qml
    ui/dialogs/RemoveConfirm.qml
    ui/dialogs/SettingsDialog.qml
    ui/dialogs/ShareDialog.qml
    ui/dialogs/ReportsDialog.qml
    ui/dialogs/UpdateDialog.qml
    ui/pages/LoginPage.qml
    ui/pages/RoomPage.qml
    ui/controls/CameraOverlay.qml
    ui/panels/MembersPanel.qml
    ui/panels/MessageToast.qml
    ui/panels/ServerDrawer.qml
    ui/panels/ServerRail.qml
    ui/panels/VoiceOverlay.qml
    ui/panels/VoicePanel.qml)
target_compile_options(RemoteCore PUBLIC /utf-8)
set(RN_SRC denoise rnn pitch kiss_fft celt_lpc nnet nnet_default parse_lpcnet_weights rnnoise_data rnnoise_tables)
list(TRANSFORM RN_SRC PREPEND "rnnoise/src/")
list(TRANSFORM RN_SRC APPEND ".c")
add_library(rn STATIC ${RN_SRC})
target_include_directories(rn PUBLIC rnnoise/include PRIVATE rnnoise/src)
set_target_properties(rn PROPERTIES AUTOMOC OFF AUTOUIC OFF)
target_compile_definitions(rn PRIVATE _USE_MATH_DEFINES RNNOISE_BUILD __SSE2__ restrict=__restrict)
target_compile_options(rn PRIVATE /O2 /utf-8 /std:c11)
target_include_directories(RemoteCore PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}" "${DEPS}/include")
target_link_directories(RemoteCore PUBLIC "${DEPS}/lib")
target_link_libraries(RemoteCore PUBLIC ChatMarkdown Qt6::Quick Qt6::Network Qt6::Multimedia rn opus speexdsp openh264 libyuv ole32 mmdevapi d3d11 dxgi dwmapi windowsapp psapi crypt32 comdlg32)
qt_add_executable(Remote WIN32 main.cpp remote.rc)
target_link_libraries(Remote PRIVATE RemoteCore)
add_executable(UiTests EXCLUDE_FROM_ALL tests/ui_test.cpp)
target_link_libraries(UiTests PRIVATE RemoteCore)
add_test(NAME Ui COMMAND UiTests)
set_tests_properties(Ui PROPERTIES TIMEOUT 60 ENVIRONMENT "QT_QUICK_BACKEND=software")
file(GLOB LIBS "${DEPS}/bin/*.dll")
foreach(target Remote UiTests)
add_custom_command(TARGET ${target} POST_BUILD
  COMMAND ${CMAKE_COMMAND} -E copy_if_different "${cmark_SOURCE_DIR}/COPYING" "$<TARGET_FILE_DIR:${target}>/cmark-gfm-LICENSE.txt"
  COMMAND ${CMAKE_COMMAND} -E copy_if_different "${CMAKE_CURRENT_SOURCE_DIR}/gemoji-LICENSE.txt" "$<TARGET_FILE_DIR:${target}>/gemoji-LICENSE.txt"
  COMMAND ${CMAKE_COMMAND} -E copy_if_different ${LIBS} "$<TARGET_FILE_DIR:${target}>")

endforeach()
set_target_properties(ChatScrollTests PROPERTIES OUTPUT_NAME RemoteScrollTest)
