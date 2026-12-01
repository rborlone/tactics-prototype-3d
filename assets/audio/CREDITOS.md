# Créditos de audio

Todo el audio del juego tiene licencia **CC0** (dominio público): se puede usar, modificar y publicar
sin pedir permiso ni dar crédito. Igual lo dejamos registrado. Los archivos de esta carpeta los genera
`tools/prepare_audio.py` a partir de los originales (recorta, normaliza y convierte).

## Música (`music/`)

| Archivo | Original | Autor | Fuente |
|---|---|---|---|
| `combate.mp3` | War Theme (ver. 2) | Spring Spring | https://opengameart.org/content/war-theme |
| `menu.mp3` | Some Militaristic Tune | Spring Spring | https://opengameart.org/content/some-militaristic-tune |
| `derrota.mp3` | Laments of the War | Cethiel | https://opengameart.org/content/laments-of-the-war |

## Efectos (`sfx/`)

| Archivos | Original | Autor | Fuente |
|---|---|---|---|
| `shot_rifle_*` | sks.wav (SKS) | Tabasco | https://opengameart.org/content/gunshot-sounds |
| `shot_sniper_*` | mosin.wav (Mosin-Nagant) | Tabasco | ídem |
| `shot_pistol_*` | cz.wav (CZ-52) | Tabasco | ídem |
| `shot_shotgun_*` | shotty.wav | Tabasco | ídem |
| `wilhelm_0` | Sesión original "Man eaten by alligator; screams" (1951), toma del grito Wilhelm | USC / Sunset Editorial (publicado por Craig Smith, 2023) | https://archive.org/details/SSE_Library_VOICES |
| `death_scream_0..3` | Otras tomas de la misma sesión | ídem | ídem |
| `death_scream_4`, `death_scream_5` | "Man's death scream" y "Male scream" | ídem | ídem |
| `death_groan_*` | "Wheezing of dying man who's been shot" | ídem | ídem |
| `pain_*` | "Man Grunts" y "Man grunts and falls off cliff" | ídem | ídem |
| `step_soft_*` | footstep_snow | Kenney | https://kenney.nl/assets/impact-sounds |
| `step_hard_*` | footstep_concrete | Kenney | ídem |
| `hit_body_*` | impactPunch_medium | Kenney | ídem |
| `body_fall_*` | impactSoft_heavy | Kenney | ídem |
| `ricochet_*` | impactMining | Kenney | ídem |
| `explosion_*` | explosionCrunch + lowFrequency_explosion | Kenney | https://kenney.nl/assets/sci-fi-sounds |
| `heal_0` | forceField | Kenney | ídem |
| `ui_click_*`, `ui_select_0`, `ui_open_0`, `overwatch_0`, `turn_start_0` | click, select, open, switch, maximize | Kenney | https://kenney.nl/assets/interface-sounds |
| `slide_0`, `throw_0` | Sintetizados (ruido filtrado) | este proyecto | `tools/prepare_audio.py` |

## Ambiente (`ambient/`)

| Archivo | Origen |
|---|---|
| `wind.wav` | Sintetizado (viento con ráfagas) |
| `night.wav` | Sintetizado (viento suave y grillos) |
| `industrial.wav` | spaceEngineLow de Kenney (sci-fi-sounds) con viento sintetizado |

Sobre el grito Wilhelm: la grabación que circula desde los años 50 pertenece a Warner Bros. Aquí se usa la
sesión original que la USC liberó con licencia CC0 en 2023; la toma se ubicó por correlación espectral.
