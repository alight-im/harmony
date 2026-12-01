pkg_check_modules(CORE_CURL REQUIRED IMPORTED_TARGET libcurl)
pkg_check_modules(CORE_CRYPTO REQUIRED IMPORTED_TARGET libcrypto>=3.0)
pkg_check_modules(CORE_JPEG REQUIRED IMPORTED_TARGET libturbojpeg)

# The grep tool's engine: ripgrep's crates, built by cargo as a static library
# (core/search) and linked into the core and harmony-tunnel. Cargo decides
# whether anything changed, so the step runs on every build.
find_program(HARMONY_CARGO cargo HINTS $ENV{HOME}/.cargo/bin REQUIRED)
set(HARMONY_SEARCH_TARGET_DIR ${CMAKE_BINARY_DIR}/cargo)
set(HARMONY_SEARCH_LIBRARY ${HARMONY_SEARCH_TARGET_DIR}/release/${CMAKE_STATIC_LIBRARY_PREFIX}harmony_search${CMAKE_STATIC_LIBRARY_SUFFIX})
add_custom_target(harmony-search-cargo
    COMMAND ${HARMONY_CARGO} build --release --quiet
            --manifest-path ${CMAKE_CURRENT_SOURCE_DIR}/search/Cargo.toml
            --target-dir ${HARMONY_SEARCH_TARGET_DIR}
    BYPRODUCTS ${HARMONY_SEARCH_LIBRARY}
    COMMENT "Building the ripgrep search library"
    USES_TERMINAL)
add_library(harmony-search STATIC IMPORTED GLOBAL)
set_target_properties(harmony-search PROPERTIES
    IMPORTED_LOCATION ${HARMONY_SEARCH_LIBRARY}
    INTERFACE_INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/search/include)
add_dependencies(harmony-search harmony-search-cargo)
find_package(Threads REQUIRED)

add_library(harmony-core STATIC
    src/search.cpp
    src/paths.cpp
    src/model_roles.cpp
    src/auth.cpp
    src/gateway.cpp
    src/tools.cpp
    src/file_tools.cpp
    src/apply_patch.cpp
    src/work_prompt.cpp
    src/chat_prompt.cpp
    src/subagent.cpp
    src/compaction.cpp
    src/agent.cpp
    src/kten.cpp
    src/kten_text.cpp
    src/kten_log.cpp
    src/store.cpp
    src/store_codec.cpp
    src/store_conversations.cpp
    src/gateway_http.cpp
    src/http_client.cpp
    src/gateway_openai.cpp
    src/gateway_responses.cpp
    src/gateway_anthropic.cpp
    src/encoding.cpp
    src/http_server.cpp
    src/api.cpp
    src/api_json.cpp
    src/api_workspaces.cpp
    src/api_account.cpp
    src/api_icons.cpp
    src/api_memory.cpp
    src/memory_tools.cpp
    src/api_files.cpp
    src/attachment_context.cpp
    src/image_fit.cpp
    src/web_tools.cpp
    src/api_artifacts.cpp
    src/api_access.cpp
    src/clerk.cpp
    src/accounts.cpp
    src/accounts_models.cpp
    src/subscriptions.cpp
    src/api_accounts.cpp
    src/api_developer.cpp
    src/api_export.cpp
    src/api_import.cpp
    src/api_crashes.cpp
    src/realtime.cpp
    src/model_catalog.cpp
    src/model_names.cpp
    src/reasoning_transfer.cpp
    src/chat_runner.cpp
    src/ws_client.cpp
    src/tunnel.cpp
    src/cancel.cpp
    src/api_tunnel.cpp
    src/api_work_folders.cpp
    src/project_context.cpp
)

target_include_directories(harmony-core PUBLIC include)
target_compile_features(harmony-core PUBLIC cxx_std_26)
target_link_libraries(harmony-core PUBLIC PkgConfig::CORE_CURL PkgConfig::CORE_CRYPTO PkgConfig::CORE_JPEG
                      harmony-search Threads::Threads ${CMAKE_DL_LIBS})

add_executable(harmony-ai-core src/main.cpp)
target_link_libraries(harmony-ai-core PRIVATE harmony-core)

add_executable(harmony-relay src/relay_main.cpp)
target_link_libraries(harmony-relay PRIVATE harmony-core)

add_executable(harmony-tunnel src/tunnel_host_main.cpp)
target_link_libraries(harmony-tunnel PRIVATE harmony-core)

add_executable(harmony-core-tests Tests/store_tests.cpp)
target_link_libraries(harmony-core-tests PRIVATE harmony-core)
target_include_directories(harmony-core-tests PRIVATE src)
add_test(NAME harmony-core-tests COMMAND harmony-core-tests)
