# Источники звука

В аудите от 29.10.2026 были отмечены несбалансированный дневной фон, избыточный бас у звука гибели, резкие пики у дверей, синтетические ветер, деревенский фон и эффекты станции. Дождевые записи в версиях 0.71.8 и 0.71.9 остаются без изменений. В 0.71.8 заменены остальные выбранные звуки, а в 0.71.9 обновлены диалоги, звук смерти игрока и баланс меню. Главная песня «За дверями тишина» сохранена и стала лучше слышна на фоне меню.

## Источники и лицензии

### Meta Open Sound, Oculus Audio Pack 01

Использованы опубликованные OGG-превью: лес днём и ночью, ветер с птицами, ручей и течение, сельский фон, курица и собаки, деревянные двери, замок и стук, шаги, скрипы, царапанье, шёпот, дыхание, человеческие вздохи и стоны, звуки упыря, щелчки интерфейса, часы, разбитое стекло и удар молотка. Источники закреплены на коммите [251c0be57d5d1b3242b91f53e0cde62ab1cb42d9](https://github.com/facebookincubator/Meta-open-sound/tree/251c0be57d5d1b3242b91f53e0cde62ab1cb42d9). Контрольные суммы проверяются при скачивании.

Атрибуция набора: **"Oculus Audio Pack 01" by Oculus VR, LLC (https://developers.meta.com/vr/downloads/package/oculus-audio-pack-1/), licensed under CC BY 4.0. Files renamed to the UCS naming convention; OGG previews transcoded from the original WAVs.**

### SFX Jar / BigSoundBank

Использованы записи колокола, паровоза, свистка локомотива, стука колёс, печатной машинки, грома, ветра и сердцебиения. Страницы источников указывают CC0 1.0: [колокол](https://sfxjar.com/bell/), [паровоз](https://sfxjar.com/steam-train/), [печатная машинка](https://sfxjar.com/typewriter/), [гром](https://sfxjar.com/thunder/), [ветер](https://sfxjar.com/wind/), [сердцебиение](https://sfxjar.com/heartbeat/). Атрибуция не требуется. Исходные MP3 конвертируются в OGG Vorbis quality 5 для единого формата игры.

## Что заменено

| Игровые файлы | Записанный источник |
| --- | --- |
| amb_day.ogg, amb_night.ogg, amb_dusk.ogg, amb_river.ogg | Лесной фон, ночной лес, ветер с птицами, ручей (Oculus Audio Pack 01) |
| amb_rain*.ogg | Дождевые записи автора проекта. Не менялись в этой версии |
| amb_wind.ogg, amb_blizzard.ogg, heartbeat.ogg | Ветер в деревне, сильный ветер в соснах, кинематографичное сердцебиение (SFX Jar) |
| life_murmur.ogg, life_dog.ogg, life_hens.ogg | Сельский дневной фон, собачий лай, курица (Oculus Audio Pack 01) |
| door_open.ogg, door_shut.ogg, latch.ogg, knock.ogg | Деревянная дверь, щеколда и стук в дверь (Oculus Audio Pack 01) |
| roof_steps.ogg, floorboard.ogg, creak.ogg | Шаги по дереву, скрип половиц (Oculus Audio Pack 01) |
| bell.ogg, rails.ogg, train.ogg, whistle.ogg, typewriter.ogg | Колокол и записи паровоза, печатная машинка (SFX Jar) |
| thunder.ogg, thunder_2.ogg, thunder_far.ogg | Два отдельных раската грома; в помещении используется дальний раскат (SFX Jar) |
| breath*.ogg, human_cry_*.ogg, growl.ogg, upyr_cry.ogg, whisper.ogg, weep.ogg, gasp.ogg, call_far.ogg, scare.ogg | Записанные дыхание, стоны, шёпот и звуки существа (Oculus Audio Pack 01) |
| tap.ogg, blip.ogg, win.ogg, lose.ogg, job_done.ogg, job_fail.ogg, reveal*.ogg, death.ogg, cup_break.ogg, hammer.ogg, tick.ogg, dawn.ogg | Сигналы интерфейса, стекло, удар, часы и птицы (Oculus Audio Pack 01) |
| Звук смерти игрока | Короткий фрагмент внутренней траурной темы theme_grief.ogg воспроизводится через SFX-канал и плавно затихает |

Дневной сельский слой содержит запись фермерского двора. Русская речь для толпы ещё не записана.

## Новые эффекты и слои

| Ресурс | Материал и обработка |
| --- | --- |
| `mill_wheel.ogg` | `amb_river`, `creak`, `floorboard` из Oculus Audio Pack 01, CC BY 4.0. Из воды, деревянных скрипов и ударов собран цикл с плавным стыком. Скрип меняется между оборотами. |
| `candle_wick.ogg`, `match.ogg` | `latch` и `scratch` из Oculus Audio Pack 01, CC BY 4.0. Фитиль и шорох собраны локальным синтезом. |
| `step_snow*.ogg`, `steps_snow.ogg` | Основа из `step_dirt` и `step_dirt_2`. Записанные удары шагов из Oculus Audio Pack 01, CC BY 4.0, дополнены синтезом снега. |
| `wind_gust.ogg` | Фрагмент `amb_wind` из SFX Jar, CC0 1.0. Фильтрация и плавные края. |
| `ui_*.ogg`, `door_open_2.ogg`, `latch_2.ogg`, `branch_creak.ogg` | Монтаж записей дерева, двери и ветра из Oculus Audio Pack 01, CC BY 4.0. В двух UI-сигналах используется синтезированный шорох страницы. |
| `page.ogg`, `fire_crackle.ogg`, `water_drip.ogg` | Локальный синтез. |
| `chain.ogg`, `glass.ogg` | Монтаж записей щеколды и стекла из Oculus Audio Pack 01, CC BY 4.0. |
| `amb_rain_heavy.ogg`, `amb_rain_drops.ogg` | Фильтрация и снижение пика исходных дорожек проекта. |
| `crow.ogg`, `crow_2.ogg` | Запись ворона G. McGrane из Акадии, 1996. Автор передал её в общественное достояние. Два фрагмента с приглушёнными верхними частотами и плавным затуханием. [Запись и условия](https://commons.wikimedia.org/wiki/File:Common_Raven.ogg) |
| `wolf.ogg`, `wolf_2.ogg` | Запись воя U.S. Fish and Wildlife Service, общественное достояние США. Два фрагмента сведены как дальний звук. [Запись и условия](https://commons.wikimedia.org/wiki/File:Wolf_howls.ogg) |

Воспроизводимый монтаж в `tools/render_foley_20261127.py` и `tools/render_soundscape_20261127.py`. Звук жерновов отдельно пока отсутствует.

## Разговоры жителей

В репозитории нет нейтральных реплик-бормотаний для семи возрастных типов персонажей. Короткие сигналы интерфейса больше не проигрываются вместо речи. Текстовые диалоги продолжаются без звукового псевдоголоса; записанные сюжетные реплики во вступительных сценах работают отдельно. Чтобы добавить речь жителей, нужны отдельные естественные возгласы и реплики для типов голоса и эмоций.

## Проверка сборки

`game/tools/refresh_sound_assets.py` сверяет SHA-256, декодирует исходники на GitHub Actions и перезаписывает только указанные в нём файлы. Дождевые записи и новый монтаж мельницы хранятся вместе с проектом. Android workflow импортирует OGG через Godot и собирает APK.

CI подтверждает декодирование ресурсов и сборку. Окончательное художественное сравнение на телефонном динамике и в наушниках требует прослушивания готовой сборки.

### Финальные сцены главы «Стук»

Восемь русских реплик в `game/assets/voice/a1c1_win/` и `game/assets/voice/a1c1_twist/`
синтезированы локально по авторскому тексту игры голосом Piper denis medium.
[Карточка модели и происхождение датасета (CC0)](https://huggingface.co/rhasspy/piper-voices/blob/main/ru/ru_RU/denis/medium/MODEL_CARD).
Версия 0.71.37: тон понижен приблизительно на один полутон, темп немного замедлен, резкие верхние частоты смягчены. Экспорт: моно Ogg Vorbis, 24 кГц, цель -18 LUFS и пик не выше -2 dBTP.
