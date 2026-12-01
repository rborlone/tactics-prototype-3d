<div align="center">

# Tactics Prototype 3D

**Juego táctico por turnos en 3D, inspirado en *Gears Tactics* y *XCOM*.**
Cobertura, flanqueo, vigilancia, habilidades de clase y una campaña de siete misiones.

![Godot](https://img.shields.io/badge/Godot-4.x-478CBF?logo=godotengine&logoColor=white)
![Lenguaje](https://img.shields.io/badge/GDScript-100%25-355570)
![Estado](https://img.shields.io/badge/estado-prototipo%20jugable-orange)

<img src="assets/preview/juego_hud.png" alt="Selección de un soldado, rango de movimiento y línea de tiro con porcentaje de acierto" width="860">

</div>

---

## Contenido

- [Características](#características)
- [Capturas](#capturas)
- [Cómo ejecutarlo](#cómo-ejecutarlo)
- [Cómo se juega](#cómo-se-juega)
- [Clases, armas y habilidades](#clases-armas-y-habilidades)
- [Misiones y campaña](#misiones-y-campaña)
- [Estructura del proyecto](#estructura-del-proyecto)
- [Herramientas y flujo de assets](#herramientas-y-flujo-de-assets)
- [Créditos y licencias](#créditos-y-licencias)
- [Hoja de ruta](#hoja-de-ruta)

## Características

- **Combate por turnos con puntos de acción:** 2 AP por soldado y turno; una baja devuelve 1 AP.
- **Cobertura y flanqueo:** cobertura media y total que reducen la probabilidad de acierto; atacar desde un lado sin cobertura la ignora. Las coberturas altas bloquean la línea de visión.
- **Vigilancia:** el soldado dispara al primer rival que se mueva a su vista durante el turno contrario (también para el enemigo).
- **5 clases y 5 armas** combinables, cada clase con una habilidad propia.
- **IA enemiga de tres niveles:** desde disparos sin estrategia hasta flanqueo, fuego concentrado y uso de vigilancia.
- **Campaña "Operación Dunas Rojas"** de 7 misiones con desbloqueo progresivo, briefing y epílogo, más escaramuzas libres.
- **Misiones en JSON:** crea las tuyas sin tocar código (tableros de 8 a 80 casillas, 4 escenarios, hasta 14 unidades).
- **Personajes animados:** soldados realistas con esqueleto propio y animaciones de carrera, disparo, agacharse en cobertura, asomarse a disparar, reacción al impacto, lanzamiento de granada, vigilancia, herido y tres tipos de muerte según el ángulo del golpe.
- **Sangre y cuerpos persistentes:** salpicaduras al impactar y charcos bajo los caídos, que quedan en el campo de batalla.
- **Interfaz moderna:** rueda de acciones radial, láser de puntería con porcentaje y nivel de cobertura, marcadores de alcance vectoriales, registro de partida, estadísticas y pantalla de fin de misión.
- **Sonido y música:** disparos reales por arma, pasos según el suelo, impactos, explosiones, gritos (con algún grito Wilhelm), ambiente por escenario y música bélica; todo CC0 ([créditos](assets/audio/CREDITOS.md)).
- **Menú de opciones:** modo de ventana, resolución, VSync y límite de FPS; calidad por niveles o ajuste fino (sombras, suavizado, SSAO, resplandor, sangre); volúmenes y opciones de juego. Todo se guarda.
- **Gráficos escalables:** cuatro niveles de calidad, probados en GPU integrada, con escenarios de Poly Haven (CC0).

## Capturas

<table>
  <tr>
    <td width="50%"><img src="assets/preview/rueda_acciones.png" alt="Rueda de acciones radial"><br><sub>Rueda de acciones (clic derecho o Tab)</sub></td>
    <td width="50%"><img src="assets/preview/combate_sangre.png" alt="Granada, daño y sangre"><br><sub>Granada, daño y muertes con sangre</sub></td>
  </tr>
  <tr>
    <td colspan="2"><img src="assets/preview/mis_escenarios.png" alt="Los cuatro escenarios: Desierto, Noche, Instalación y Cantera"><br><sub>Los cuatro escenarios: Desierto, Noche, Instalación y Cantera</sub></td>
  </tr>
</table>

## Cómo ejecutarlo

### Requisitos

- [Godot](https://godotengine.org/download) **4.3 o superior** (desarrollado y probado con 4.7.2).
- Una GPU con Vulkan. Funciona en una GPU integrada (por ejemplo Intel Iris Xe) usando la calidad Baja o Media.

### Pasos

```bash
git clone https://github.com/rborlone/tactics-prototype-3d.git
cd tactics-prototype-3d

# Primera vez tras clonar: importar los assets (música, sonidos, modelos, texturas).
# Sin este paso el juego arranca sin música y sin parte de los assets.
godot --headless --path . --import

# Opción A: ejecutar directamente
godot --path .

# Opción B: abrir en el editor y pulsar F5
godot --path . --editor
```

La escena principal es `main.tscn`.

### Escenario realista

El terreno, las rocas, las cajas y el cielo vienen de [Poly Haven](https://polyhaven.com) (CC0) y **vienen incluidos** en `assets/realistic/` (~52 MB). Si quieres volver a descargarlos o agregar otros (necesita Python 3 y conexión a internet):

```bash
python3 tools/fetch_polyhaven.py assets/realistic
```

Es idempotente: no repite lo ya descargado.

## Cómo se juega

Elige tu escuadra de 3 soldados (clases repetibles), una misión o una escaramuza, y elimina a todos los enemigos antes de que eliminen a tu escuadra.

| Entrada | Acción |
|---|---|
| **Clic** | Seleccionar, mover o disparar |
| **Clic derecho / Tab** | Rueda de acciones |
| **1** | Habilidad de clase |
| **2** | Vigilancia |
| **Espacio** | Fin de turno |
| **Esc** | Cancelar, o menú de pausa (registro, estadísticas, ajustes, ayuda) |
| **Botón central + arrastrar** | Rotar e inclinar la cámara (también Q / E) |
| **Arrastrar con clic izquierdo** | Mover la cámara (también flechas, WASD o el mouse en el borde) |
| **Rueda del ratón** | Zoom |
| **F** | Centrar la cámara en el soldado seleccionado |
| **F11** | Pantalla completa |
| **R** | Reiniciar la misión |

### Probabilidad de acierto

El láser de puntería y la etiqueta del enemigo muestran el nivel de cobertura (**rojo** expuesto, **naranja** media, **azul** total) y la probabilidad de acierto:

```
probabilidad = puntería − 3 × distancia − penalización_de_cobertura + bonus
               (limitada entre 5 % y 95 %)
```

- **Distancia:** en casillas, medida como |dx| + |dy|.
- **Cobertura:** −25 % la media, −45 % la total. Solo cuenta si está del lado del atacante; flanquear la ignora.
- **Bonus:** −20 en ráfaga, −10 en vigilancia, +40 en tiro certero.

## Clases, armas y habilidades

| Clase | HP | Puntería | Daño | Alcance | Mov. | Habilidad |
|---|:-:|:-:|:-:|:-:|:-:|---|
| **Soldado** | 6 | 70 | 3 | 8 | 5 | **Granada:** explosión 3×3 (daño 3, alcance 6) |
| **Francotirador** | 4 | 80 | 4 | 12 | 5 | **Tiro certero:** +40 puntería y +2 daño (2 AP) |
| **Pesado** | 8 | 60 | 3 | 7 | 4 | **Ráfaga:** 3 disparos con −20 puntería (2 AP) |
| **Explorador** | 5 | 65 | 2 | 8 | 6 | **Carrera:** hasta 10 casillas por 1 AP |
| **Apoyo** | 5 | 65 | 2 | 8 | 5 | **Botiquín:** cura 3 HP a un aliado a 4 casillas o menos |

Las habilidades tienen enfriamiento de 2 a 3 turnos. Las armas modifican las estadísticas de la clase:

| Arma | Puntería | Daño | Alcance | Mov. | Descripción |
|---|:-:|:-:|:-:|:-:|---|
| **Lancer** | 0 | 0 | 0 | 0 | Fusil de asalto equilibrado |
| **Escopeta** | +10 | +2 | −4 | 0 | Devastadora de cerca |
| **Longshot** | +10 | +1 | +4 | −1 | Rifle de francotirador |
| **Hammerburst** | +10 | −1 | +2 | 0 | Fusil de precisión |
| **Pistola** | +15 | +1 | −3 | +1 | Ligera y precisa |

Los modelos 3D de las armas son low-poly, salvo el **Lancer**, que ya tiene versión realista generada con IA. El juego usa automáticamente `assets/models/ai_weapon_<arma>.glb` cuando existe. El disparo es una bala trazadora diminuta con estela y fogonazo, y la escopeta lanza varios perdigones.

### Dificultad

| Nivel | Enemigos | Comportamiento |
|---|---|---|
| **Fácil** | 3, con −1 HP | Disparan sin estrategia y rara vez usan habilidades |
| **Normal** | 4 | Usan cobertura, eligen mejores objetivos y emplean habilidades |
| **Difícil** | 4, con +1 HP | Flanquean, evitan zonas peligrosas, concentran fuego y usan vigilancia |

## Misiones y campaña

La campaña **Operación Dunas Rojas** encadena siete misiones; cada victoria desbloquea la siguiente.

| # | Misión | Escenario | Dificultad |
|:-:|---|---|---|
| 1 | Tormenta del desierto | Desierto | Normal |
| 2 | Escaramuza en la duna | Desierto | Fácil |
| 3 | Emboscada en el cañón | Cantera | Difícil |
| 4 | Puesto abandonado | Instalación | Normal |
| 5 | Noche sin luna | Noche | Difícil |
| 6 | Asalto a la cantera | Cantera | Normal |
| 7 | Último bastión | Instalación | Difícil |

Cada misión es un archivo `.json`. El juego lee las que vienen en `missions/` y `campaigns/`, y las tuyas desde `user://missions/` y `user://campaigns/` (hay un botón para abrir esa carpeta desde la pantalla de misiones). Las que tienen errores se marcan en rojo con la lista de problemas.

El formato completo está documentado en [`docs/misiones.md`](docs/misiones.md).

## Estructura del proyecto

```
.
├── main.tscn / main.gd      Escena principal y casi toda la lógica del juego (GDScript)
├── audio.gd                 Música, ambiente y efectos de sonido
├── settings.gd              Ajustes guardados (pantalla, gráficos, audio, juego)
├── options_menu.gd          Menú de opciones
├── project.godot            Configuración del proyecto
├── missions/                Misiones incluidas (JSON)
├── campaigns/               Campañas incluidas (JSON)
├── assets/
│   ├── models/              Soldados, enemigos, armas y coberturas (GLB)
│   ├── textures/            Texturas del suelo
│   ├── audio/               Música, efectos y ambiente (CC0, ver CREDITOS.md)
│   └── preview/             Capturas de pantalla
├── docs/
│   ├── misiones.md          Formato de misiones y campañas
│   └── soldados_ia.md       Flujo de generación de soldados con IA y animaciones
└── tools/                   Scripts de generación de assets (Blender y Python)
```

Se ignoran en git: `.godot/` y `assets/external/` (material de trabajo de IA), salvo las imágenes de referencia en `assets/external/ref/`. Godot no importa `assets/external/` (tiene un `.gdignore`).

## Herramientas y flujo de assets

| Script | Para qué |
|---|---|
| `tools/prepare_audio.py` | Prepara los sonidos de `assets/audio/` desde los paquetes CC0 (recorta disparos, normaliza, sintetiza viento y barrida) |
| `tools/fetch_polyhaven.py` | Descarga los assets CC0 de Poly Haven (texturas, modelos, cielo HDR) |
| `tools/make_assets.py` | Genera con Blender los modelos low-poly: coberturas y armas (y soldados de respaldo) |
| `tools/rig_ai_soldier.py` | Orienta, escala y riguea un soldado generado con IA (esqueleto de 13 huesos con idle, run, shoot y die) |
| `tools/add_soldier_anims.py` | Añade al soldado ya rigeado las animaciones de cobertura, impacto, granada, vigilancia, herido y muertes |
| `tools/ai_gen_image.py`, `ai_gen_weapons.py` | Generación de imágenes de referencia |
| `tools/ai_image_to_3d.py` | Conversión de imagen a modelo 3D con TRELLIS |
| `tools/prep_ai_weapon.py` | Prepara un arma generada con IA (orienta el cañón solo, escala, punto de agarre y boca del cañón) |
| `tools/prep_all_weapons.sh` | Prepara en lote todas las armas crudas de una carpeta |

Los modelos de los soldados se generaron con IA (imagen con FLUX y conversión a 3D con TRELLIS, mediante Spaces públicos de Hugging Face) y se riguearon con un esqueleto propio. El detalle del proceso y de las animaciones está en [`docs/soldados_ia.md`](docs/soldados_ia.md).

Las herramientas de Blender se ejecutan así:

```bash
blender --background --python tools/add_soldier_anims.py -- entrada.glb salida.glb [carpeta_preview]
```

## Créditos y licencias

- **Motor:** [Godot Engine](https://godotengine.org) (licencia MIT).
- **Terreno, rocas, cajas, barriles y cielo:** [Poly Haven](https://polyhaven.com/license), licencia CC0.
- **Soldados:** generados con IA (FLUX para la imagen y [TRELLIS](https://github.com/microsoft/TRELLIS) para el modelo 3D) y rigeados para este proyecto.
- **Armas y coberturas:** modeladas por código con Blender (`tools/make_assets.py`).

> **Licencia del código:** aún no se ha definido. Hasta entonces, todos los derechos están reservados por el autor.

## Hoja de ruta

- [ ] Movimiento libre sin casillas, al estilo *Gears Tactics*, con cobertura geométrica por ángulo de disparo.
- [ ] Armas realistas generadas con IA: Lancer listo; faltan Escopeta, Longshot, Hammerburst y Pistola (limitadas por la cuota diaria de Hugging Face).
- [ ] Objetivos de misión distintos a eliminar enemigos.
- [ ] Escenarios nuevos: nieve, selva y ciudad.
- [ ] Guardar y cargar partida.
- [x] Sonido y música.
- [ ] Ajuste de equilibrio de la probabilidad de acierto, y desglose del cálculo en el registro.
- [x] Opción para desactivar la sangre.
