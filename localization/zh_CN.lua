return {
    descriptions = {
        Other = {
            teo_show_original = {
                name = "显示原版翻译",
                text = {
                    "在卡牌详细描述中显示",
                    "原来mod的本地化",
                    "用于对照翻译质量",
                    "悬停卡牌时按 H 可临时隐藏",
                }
            },
            teo_show_original_blind = {
                name = "显示盲注原版翻译",
                text = {
                    "在盲注挑战中显示",
                    "原来mod的中文翻译",
                    "用于对照翻译质量",
                }
            },
            teo_story = {
                name = "显示故事",
                text = {
                    "在卡牌悬停详情中显示",
                    "本地化条目里的注释",
                    "（译者写的背景故事）",
                    "悬停卡牌时按 H 可临时隐藏"
                }
            },
            teo_runtime_override = {
                name = "在内存中动态翻译",
                text = {
                    "在内存中动态应用翻译",
                    "无需重启游戏或返回主菜单",
                    "不会修改磁盘上的文件",
                    "关闭时：写入文件（磁盘模式）"
                }
            },
            teo_enable_ai = {
                name = "启动 AI 翻译",
                text = {
                    "使用你配置的 AI 接口自动翻译",
                    "遇到未翻译内容时自动调用",
                    "需要先配置 API URL、模型和 API Key"
                }
            },
            teo_disable_edge_sidebar = {
                name = "关闭侧边栏",
                text = {
                    "勾选可以彻底关闭侧边栏"
                }
            },
            teo_disable_island = {
                name = "关闭灵动岛",
                text = {
                    "勾选可以隐藏顶部的翻译进度条"
                }
            },
            teo_enable_debug = {
                name = "启用DEBUG模式",
                text = {
                    "启动DEBUG模式会在控制台",
                    "看到更多日志"
                }
            },
            teo_ai_cache_manager = {
                name = "AI缓存管理",
                text = {
                    "查看和管理AI翻译缓存",
                    "可以清除单个或全部Mod的AI缓存"
                }
            }
        }
    },
    misc = {
        dictionary = {
            teo_reload = "手动重载",
            teo_adapted_mods = "适配的模组",
            teo_adapted_mods2 = "已适配的模组",
            teo_adapted_mods3 = "人工翻译的模组列表",
            b_t_by = "译者：",
            teo_show_original = "显示原版翻译",
            teo_show_original_blind = "显示盲注原版翻译",
            teo_original_tooltip = "原版翻译",
            teo_original_en_tooltip = "原版英文",
            teo_story = "显示故事",
            teo_story_tooltip = "故事",
            teo_actions = "操作",
            teo_optional_config = "可选配置",
            teo_runtime_override = "在内存中动态翻译",
            teo_enable_ai = "启用AI翻译",
            teo_disable_edge_sidebar = "关闭侧边栏",
            teo_disable_island = "关闭灵动岛",
            teo_island_running = "后台翻译",
            teo_island_cards = "卡牌翻译",
            teo_island_done = "翻译完成",
            teo_island_idle = "翻译就绪",
            teo_island_free = "空闲",
            teo_island_queue = "队列 %d",
            teo_island_cards_count = "%d 张",
            teo_island_cards_active = "%d 张进行中",
            teo_island_session = "会话已译 %d 张",
            teo_island_concurrency = "并发 %d/%d",
            teo_island_requests = "累计请求 %d",
            teo_island_failed = "失败 %d",
            teo_set_api_key = "设置AI翻译",
            teo_api_key_popup_title = "请输入 AI 接口配置",
            teo_api_settings_popup_title = "AI 翻译接口配置",
            teo_api_url_label = "API URL",
            teo_api_url_placeholder = "https://api.example.com/v1/chat/completions",
            teo_api_model_label = "模型名称",
            teo_api_model_placeholder = "Index-Translate-35B-A3B / gpt-4o-mini / claude-sonnet-4-5",
            teo_api_key_label = "API Key",
            teo_api_key_placeholder = "sk-...",
            teo_api_subtitle_index = "B 站免费公共接口，无需 API Key，请求过快可能被限流",
            teo_api_subtitle = "支持 DeepSeek / OpenAI 兼容 / Claude / Gemini 接口，需要 API Key",
            teo_api_key_label_optional = "API Key（免费接口可留空）",
            teo_api_glossary_label = "术语表（可选）",
            teo_api_glossary_placeholder = "碳纤维:carbon fiber, 抗裂缝:crack resistance",
            teo_api_current = "当前接口：",
            teo_api_presets = "接口预设",
            teo_api_preset_index = "Index-Translate（免费）",
            teo_api_preset_deepseek = "DeepSeek",
            teo_api_preset_openai = "OpenAI 兼容",
            teo_api_preset_claude = "Claude",
            teo_api_preset_gemini = "Gemini",
            teo_api_index_models = "免费模型",
            teo_api_provider_index = "Index-Translate 免费接口",
            teo_api_provider_openai = "OpenAI 兼容接口",
            teo_api_provider_claude = "Claude 接口",
            teo_api_provider_gemini = "Gemini 接口",
            teo_b_set = "确认",
            teo_b_cancel = "取消",
            teo_b_clear = "清空内容",
            teo_b_paste = "粘贴",
            teo_b_get_key = "获取API文档",
            teo_enable_debug = "启用DEBUG模式",
            teo_ai_cache_manager = "AI缓存管理",
            teo_no_ai_cache = "暂无AI缓存",
            teo_clear_cache = "清除",
            teo_clear_all_cache = "清除全部AI缓存",
            teo_b_test_api = "检测可用性",
            teo_test_translation_title = "翻译测试",
            teo_test_input_label = "输入要翻译的文本：",
            teo_test_input_placeholder = "输入英文文本...",
            teo_b_translate = "翻译",
            teo_test_result_label = "翻译结果：",
            teo_test_result_placeholder = "等待翻译...",
            teo_test_translating = "正在翻译...",
            teo_test_error_empty = "请输入要翻译的文本",
            teo_test_error_no_key = "请先配置 API Key",
            teo_test_error_missing_config = "请先配置 API URL、模型名称和 API Key",
            teo_test_error_prefix = "错误: ",
            teo_api_alert_invalid = "配置未保存，请修正下方标红的字段",
            teo_form_err_url_empty = "请填写 API URL",
            teo_form_err_url_scheme = "URL 需要以 http:// 或 https:// 开头",
            teo_form_err_model_empty = "请填写模型名称",
            teo_form_err_key_empty = "当前接口需要 API Key",
            teo_no_ai_cache_hint1 = "翻译过的卡牌会自动缓存到 impl/ai/",
            teo_no_ai_cache_hint2 = "下次启动直接读取，不会重复请求",
            teo_open_cache_dir = "打开缓存目录",
            teo_cache_col_mod = "模组",
            teo_cache_col_count = "条目",
            teo_cache_col_action = "操作",
            teo_mods_search_placeholder = "搜索模组名",
            teo_mods_search_empty = "没有匹配的模组",
            teo_mods_search_empty_hint = "没有找到包含「%s」的模组",
            teo_mods_search_empty_hint2 = "删掉搜索词即可看全部",
            teo_mods_empty_title = "还没有适配的模组",
            teo_mods_empty_hint1 = "把汉化文件放进 impl/mods/<模组ID>/",
            teo_mods_empty_hint2 = "重新打开这个页面就能识别到",
            teo_open_mods_dir = "打开目录",
            teo_ai_alert_enabled_line1 = "AI 翻译已开启，但接口配置不完整",
            teo_ai_alert_enabled_line2 = "缺少 URL / 模型 / API Key 时不会发起请求",
            teo_ai_alert_cancel_line1 = "已取消开启：接口配置不完整",
            teo_ai_alert_cancel_line2 = "先配置好接口，再回来打开这个开关",
            teo_ai_alert_action = "去设置",
        },
    },
}
