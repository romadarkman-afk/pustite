# Архитектура «Пустите»

Открывай корень репозитория в Codex, а `game/project.godot` в Godot. Точка входа `game/scenes/boot.tscn`, логика запуска в `game/scripts/boot.gd`.

| Часть | Где искать |
|---|---|
| Жизненный цикл и данные | `game/scripts/autoload/`. `Game` держит состояние активной игры, `Nav` переключает экраны, `Save` хранит настройки и прогресс, `Sfx` отвечает за звук, `ResolutionManager` за размеры |
| Правила партии | `game/scripts/core/match.gd`, `clues.gd`, `day_checkpoint.gd`, `night_report.gd`, `progress.gd`, `recap.gd`. Настройки в `game/config/balance_*.tres` |
| Кампания и повествование | `core/campaign.gd`, `core/scenes.gd`, `core/guests.gd`, `game/config/campaign_chapters.json`, `game/config/slides*.json` |
| Боты, социальные реакции и тексты | `game/scripts/ai/`, `core/feelings.gd`, `core/villager.gd`, `loc/social_content.gd`, `loc/ru.gd` и другие локали |
| Карта, маршруты и движение | `game/config/village_*.tres`, `game/scripts/village/village_view.gd` (отрисовка и геометрия), `crowd.gd` (жители и маршруты), `villager_figure.gd` и `folk_motion.gd` (фигуры и позы), `game/shaders/figure_weather.gdshader` |
| Интерфейс | `game/scripts/ui/`, в том числе `screens/`, `door_inspection.gd`, `howto_art.gd`. Закрепление подписей и реплик зависит от фактической позиции фигуры и камеры |
| Материалы и звук | `game/assets/village/realistic/maps/` (спрайты зданий), `game/assets/folk/` (состав, реквизит, кадры походки), `game/assets/ui/`, `game/assets/music/`, `game/assets/sfx/`. Озвучка описана в [voiceover-setup.md](voiceover-setup.md) |
| Проверки и Android | `game/scripts/tests/`, `tools/ci_run_cases.sh`, `game/MANIFEST.txt`, `game/export_presets.cfg`, `.github/workflows/tests.yml` и `android.yml` |

Кампания берёт схему карты из `.tres` и подставляет параметры главы из JSON. У постройки `art_door` задаёт прямоугольник двери в долях рисунка, низ двери привязан к точке на карте. При замене спрайта проверь этот якорь, коллизии, глубину, ночную графику и маршрут NPC. При сохранении прогресса меняй формат с учётом уже установленных версий. При добавлении игровых ресурсов сверяй `MANIFEST.txt` с правилами CI, сохраняй относящиеся к ресурсам `.uid` и `.import`.

Подробности сюжета в [STORY.md](STORY.md), проверок и выпуска в [TESTING.md](TESTING.md).
