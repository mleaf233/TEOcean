return {
    descriptions = {
        Other = {
            teo_show_original = {
                name = "Show Original Translation",
                text = {
                    "Show the mod's original",
                    "localization in card description",
                    "For translation quality comparison",
                    "Press H while hovering a card to hide it temporarily",
                }
            },
            teo_show_original_blind = {
                name = "Show Original Blind Translation",
                text = {
                    "Show the mod's original",
                    "Chinese localization in blinds",
                    "For translation quality comparison"
                }
            },
            teo_story = {
                name = "Show Story",
                text = {
                    "Show comments (background story)",
                    "written in the localization",
                    "entries on card hover popup",
                    "Press H while hovering a card to hide it temporarily"
                }
            },
            teo_runtime_override = {
                name = "Runtime Override (In-Memory)",
                text = {
                    "Apply translations dynamically in memory",
                    "No need to restart game or return to menu",
                    "Does not modify files on disk",
                    "When OFF: Write to files (Disk Mode)"
                }
            },
            teo_enable_ai = {
                name = "Enable AI Translation",
                text = {
                    "Use configured AI API to auto-translate",
                    "Automatically called when untranslated",
                    "content is encountered",
                    "Requires API URL, model and API key"
                }
            },
            teo_disable_edge_sidebar = {
                name = "Disable Sidebar",
                text = {
                    "Check to completely disable the sidebar"
                }
            },
            teo_disable_island = {
                name = "Disable Dynamic Island",
                text = {
                    "Check to hide the translation progress pill"
                }
            },
            teo_enable_debug = {
                name = "Enable DEBUG Mode",
                text = {
                    "Enabling DEBUG mode will show",
                    "more logs in the console"
                }
            },
            teo_ai_cache_manager = {
                name = "AI Cache Manager",
                text = {
                    "View and manage AI translation cache",
                    "Can clear individual or all mod AI cache"
                }
            }
        }
    },
    misc = {
        dictionary = {
            teo_reload = "Manual Reload",
            teo_adapted_mods = "Adapted Mods",
            teo_adapted_mods2 = "Adapted Mods",
            teo_adapted_mods3 = "Artificial Translation Mod List",
            b_t_by = "loc by: ",
            teo_show_original = "Show Original Translation",
            teo_show_original_blind = "Show Original Blind Translation",
            teo_original_tooltip = "Original Translation",
            teo_original_en_tooltip = "Original (EN)",
            teo_story = "Show Story",
            teo_story_tooltip = "Story",
            teo_actions = "Actions",
            teo_optional_config = "Optional Config",
            teo_runtime_override = "Runtime Override (In-Memory)",
            teo_enable_ai = "Enable AI Translation",
            teo_disable_edge_sidebar = "Disable Sidebar",
            teo_disable_island = "Disable Dynamic Island",
            teo_island_running = "Translating",
            teo_island_cards = "Card Translation",
            teo_island_done = "Done",
            teo_island_idle = "Ready",
            teo_island_free = "Idle",
            teo_island_queue = "Queue %d",
            teo_island_cards_count = "%d cards",
            teo_island_cards_active = "%d in progress",
            teo_island_session = "%d translated",
            teo_island_concurrency = "Active %d/%d",
            teo_island_requests = "%d requests",
            teo_island_failed = "%d failed",
            teo_set_api_key = "Set AI API",
            teo_api_key_popup_title = "Enter AI API Settings",
            teo_api_settings_popup_title = "AI API Settings",
            teo_api_url_label = "API URL",
            teo_api_url_placeholder = "https://api.example.com/v1/chat/completions",
            teo_api_model_label = "Model Name",
            teo_api_model_placeholder = "Index-Translate-35B-A3B / gpt-4o-mini / claude-sonnet-4-5",
            teo_api_key_label = "API Key",
            teo_api_key_placeholder = "sk-...",
            teo_api_subtitle_index = "Bilibili's free public endpoint - no API key needed; heavy traffic may be throttled",
            teo_api_subtitle = "DeepSeek / OpenAI-compatible / Claude / Gemini endpoints, API key required",
            teo_api_key_label_optional = "API Key (optional for the free endpoint)",
            teo_api_glossary_label = "Glossary (optional)",
            teo_api_glossary_placeholder = "carbon fiber:碳纤维, crack resistance:抗裂缝",
            teo_api_current = "Current endpoint: ",
            teo_api_presets = "Presets",
            teo_api_preset_index = "Index-Translate (free)",
            teo_api_preset_deepseek = "DeepSeek",
            teo_api_preset_openai = "OpenAI compatible",
            teo_api_preset_claude = "Claude",
            teo_api_preset_gemini = "Gemini",
            teo_api_index_models = "Free models",
            teo_api_provider_index = "Index-Translate (free)",
            teo_api_provider_openai = "OpenAI compatible",
            teo_api_provider_claude = "Claude",
            teo_api_provider_gemini = "Gemini",
            teo_b_set = "Confirm",
            teo_b_cancel = "Cancel",
            teo_b_clear = "Empty",
            teo_b_paste = "Paste",
            teo_b_get_key = "Get API Docs",
            teo_enable_debug = "Enable DEBUG Mode",
            teo_ai_cache_manager = "AI Cache Manager",
            teo_no_ai_cache = "No AI Cache",
            teo_clear_cache = "Clear",
            teo_clear_all_cache = "Clear All AI Cache",
            teo_b_test_api = "Test Availability",
            teo_test_translation_title = "Translation Test",
            teo_test_input_label = "Enter text to translate:",
            teo_test_input_placeholder = "Enter English text...",
            teo_b_translate = "Translate",
            teo_test_result_label = "Translation Result:",
            teo_test_result_placeholder = "Waiting for translation...",
            teo_test_translating = "Translating...",
            teo_test_error_empty = "Please enter text to translate",
            teo_test_error_no_key = "Please configure API Key first",
            teo_test_error_missing_config = "Please configure API URL, model and API key first",
            teo_test_error_prefix = "Error: ",
            teo_api_alert_invalid = "Not saved - fix the highlighted fields below",
            teo_form_err_url_empty = "API URL is required",
            teo_form_err_url_scheme = "URL must start with http:// or https://",
            teo_form_err_model_empty = "Model name is required",
            teo_form_err_key_empty = "This endpoint requires an API key",
            teo_no_ai_cache_hint1 = "Translated cards are cached under impl/ai/",
            teo_no_ai_cache_hint2 = "Read on next launch, no repeat requests",
            teo_open_cache_dir = "Open Cache Folder",
            teo_cache_col_mod = "Mod",
            teo_cache_col_count = "Entries",
            teo_cache_col_action = "Action",
            teo_mods_search_placeholder = "Search mods",
            teo_mods_search_empty = "No matching mods",
            teo_mods_search_empty_hint = "No mod contains \"%s\"",
            teo_mods_search_empty_hint2 = "Clear the search box to see all",
            teo_mods_empty_title = "No adapted mods yet",
            teo_mods_empty_hint1 = "Put localization files into impl/mods/<modID>/",
            teo_mods_empty_hint2 = "Reopen this page to pick them up",
            teo_open_mods_dir = "Open Folder",
            teo_ai_alert_enabled_line1 = "AI translation is on but the endpoint is incomplete",
            teo_ai_alert_enabled_line2 = "No request is sent without URL / model / API key",
            teo_ai_alert_cancel_line1 = "Cancelled: the endpoint is incomplete",
            teo_ai_alert_cancel_line2 = "Configure the endpoint, then turn this back on",
            teo_ai_alert_action = "Configure",
        },
    }
}
