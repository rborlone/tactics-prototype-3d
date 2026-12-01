# Soldados realistas: flujo de imagen a 3D con IA

Objetivo: reemplazar los soldados de bloques por modelos realistas, con esqueleto y animaciones,
que se vean a la altura del escenario (ver `assets/preview/juego_laser.png`).

## Quién hace qué

| Paso | Quién | Herramienta |
|---|---|---|
| 1. Arte de referencia (imagen del soldado en pose A) | Claude vía MCP, o tú en la web | Higgsfield |
| 2. Convertir la imagen en un modelo 3D | Tú | Tripo, Meshy o Hunyuan3D (webs de imagen a 3D) |
| 3. Poner esqueleto y animaciones | Tú | Mixamo (gratis, pide cuenta de Adobe) |
| 4. Reducir polígonos, escalar, orientar y exportar | Claude | Blender (ya instalado) |
| 5. Conectar al juego (arma en la mano, animaciones, variantes) | Claude | Godot |

**Empezar con UN soldado de prueba.** Hay 5 clases x 2 bandos = 10 variantes; solo vale la pena
hacerlas todas si el primero convence.

## Paso 1: prompts para la imagen de referencia

Los prompts describen el diseño sin nombrar juegos ni franquicias, para que el resultado sea
original y se pueda publicar sin problemas de derechos.

Requisitos de la imagen para que la conversión a 3D funcione bien:
- Cuerpo completo, **pose A** (brazos algo separados del cuerpo, piernas separadas).
- **Fondo liso y claro**, sin sombras fuertes en el suelo, iluminación pareja.
- **Sin arma en las manos** (el arma se monta aparte en el juego).
- Vista frontal; si la herramienta lo permite, generar también vista lateral y trasera.

### Soldado base (aliado)
```
Full body character concept, front view, A-pose, plain light gray background, even studio
lighting. Heavily armored futuristic space marine, realistic game-ready design. Bulky power
armor in matte steel blue with worn paint and scratches, oversized layered shoulder pauldrons
with gold trim, broad barrel chest plate with a small glowing cyan core, dark fabric tabard
hanging from the belt, large knee guards, armored forearms and thick gauntlets, heavy boots,
rounded helmet with a wide glowing cyan visor and a vented mouth grille, backpack with twin
exhaust pipes. Hands empty, no weapon. Photorealistic materials, high detail, 3D render.
```

### Variante enemiga
```
(same prompt, but) corrupted version: black and dark crimson armor, spiked shoulder pauldrons,
two short horns on the helmet and a crest, glowing red visor and chest core, battle damage,
rust and scorch marks. Hands empty, no weapon.
```

### Detalles por clase (añadir al prompt base)
- **Soldado:** two grenades on the belt, gold crest on the helmet.
- **Pesado:** much bulkier, extra shoulder plates, thick chest plate, wide helmet plate.
- **Francotirador:** hooded cloak, single glowing monocle eye, slimmer build.
- **Explorador:** light armor, tall antenna on the backpack, goggles, leaner build.
- **Apoyo:** white helmet stripe, red medical cross on the backpack and chest.

## Paso 2: imagen a 3D
- Subir la imagen a Tripo, Meshy o Hunyuan3D y exportar **GLB o FBX con textura**.
- Pedir modelo **con textura PBR** si la herramienta lo ofrece.
- Es normal que salga con 50.000 a 300.000 triángulos: lo reduzco yo en el paso 4.
- Revisar que las **manos queden abiertas y separadas** del cuerpo (si se pegan al torso, el
  rig de Mixamo falla).

## Paso 3: Mixamo (esqueleto + animaciones)
1. Subir el modelo a mixamo.com, colocar los marcadores (mentón, muñecas, codos, rodillas, ingle)
   y dejar que haga el auto-rig.
2. Descargar **una vez "con piel"** en pose T/A (formato FBX para Unity o glTF si existe).
3. Descargar estas animaciones **sin piel** (solo el movimiento), "In place" activado:
   - reposo con rifle (`Rifle Idle`)
   - carrera con rifle (`Rifle Run`)
   - disparo (`Firing Rifle`)
   - muerte (`Death From The Front`, o similar)
4. Dejar todo en `assets/external/` (carpeta nueva; no se versiona).

## Pasos 4 y 5 (los hago yo)
- Reducir el modelo a unos 8.000-15.000 triángulos, bajar la textura a 1k y exportar GLB.
- Normalizar altura (~1.4 m), base en el suelo y frente hacia -Z.
- Mapear las animaciones de Mixamo a `idle`, `run`, `shoot` y `die`.
- Montar el arma en el hueso de la mano derecha y fijar el punto de disparo (`Muzzle`).
- Enemigos y clases: tinte de materiales y accesorios; si hay un modelo por clase, mejor.

## Riesgos conocidos
- La calidad de imagen a 3D es **variable**: puede salir con manos fundidas, simetría rota o
  texturas borrosas. Hay que probar con 2 o 3 imágenes antes de elegir.
- Cada clase distinta es una generación distinta, y el estilo entre ellas puede no coincidir.
- Mixamo puede rechazar mallas con extremidades pegadas al cuerpo.
- Revisar los **términos de uso comercial** de cada herramienta si el juego se va a publicar.

## Animaciones extra (`tools/add_soldier_anims.py`)

Los soldados salen de `rig_ai_soldier.py` con `idle`, `run`, `shoot` y `die`. El resto se añade
reimportando el GLB ya rigeado (no hace falta el modelo crudo de TRELLIS):

```
blender --background --python tools/add_soldier_anims.py -- entrada.glb salida.glb [carpeta_preview]
```

Es idempotente (se puede repetir sobre un GLB que ya las tenga) y usa 30 fps, igual que el rig.

| Animación | Cuándo la usa el juego |
|---|---|
| `idle` (bucle) | Reposo de pie en postura de combate: pie izquierdo adelantado, rodillas flexionadas, torso inclinado y arma baja (reemplaza el `idle` erguido del rig) |
| `run` (bucle) | Carrera: ciclo de 0,53 s (dos zancadas) con fase de vuelo, rodilla alta y giro de hombros; acompasado con 0,2 s por casilla (`RUN_STEP_TIME`) |
| `shoot` | Disparo de pie: alza el arma desde la postura de combate, retrocede y vuelve (fogonazo a los 0,08 s) |
| `slide` | Barrida al llegar corriendo (2+ casillas) a una casilla con cobertura contigua: último tramo en 0,45 s con polvo; termina agachado |
| `crouch` (bucle) | Soldado con cobertura contigua; se gira hacia ella |
| `cover_shoot` | Dispara desde la cobertura: se asoma, el fogonazo sale a los 0,27 s y se agacha |
| `hit` / `crouch_hit` | Recibe un impacto (de pie / agachado), con destello rojo y empujón |
| `throw` | Lanzar granada (la granada sale a los 0,33 s) |
| `watch` (bucle) | En Vigilancia, si no está en cobertura |
| `idle_hurt` (bucle) | Con un tercio de la vida o menos |
| `die` / `die_fwd` / `die_side` | Muerte según el ángulo del golpe: de frente, por la espalda, de costado |

La pose base de los brazos (las manos sobre el arma) la resuelve `rig_ai_soldier.py` por soldado; el script la
lee del fotograma 1 de `idle` del GLB, así que todas las animaciones nuevas mantienen las manos en el arma.

**Manos en el arma (en el juego):** `arm_ik.gd` es un IK de dos huesos por brazo que, después de cada animación,
lleva la mano derecha a la empuñadura y la izquierda al guardamanos (`SUPPORT_GRIP` en `main.gd`, distinto por
arma), con los codos hacia abajo y afuera. El efector es el **centro real de la mano de la malla**, no el extremo
del hueso: en estos modelos la mano queda ~15 cm al costado del antebrazo, y con un IK normal (TwoBoneIK3D) el
arma se veía flotando. `tools/hand_rest.py` mide ese centro (`HAND_REST` en `main.gd`). El IK se apaga al lanzar
la granada y al morir. Las animaciones giran el torso para adelantar el hombro izquierdo (`TORSO_GIRO`, 16°) y
el arma al revés, para que siga apuntando al frente. En Godot 4.3+ la pose con el IK aplicado solo se lee en la
señal `skeleton_updated`.

Prioridad de postura en reposo: cobertura > Vigilancia > herido > de pie (`_stance` en `main.gd`).

## Armas realistas con IA

Flujo por arma (la imagen de referencia va en `assets/external/ref/weapons/`, que no se versiona):

1. **Imagen:** `tools/ai_gen_weapons.py` genera candidatas con FLUX (cañón a la derecha, fondo liso, vista de costado).
2. **3D:** `tools/ai_image_to_3d.py <imagen> <salida.glb>` las convierte con TRELLIS (Space público de Hugging Face).
   El plan gratuito de ZeroGPU da **una generación al día por identidad** (con token y sin token cuentan aparte);
   al agotarse dice "exceeded your ZeroGPU quota ... try again in 23:xx".
3. **Preparar:** `tools/prep_ai_weapon.py` (o `tools/prep_all_weapons.sh` para todas) orienta el arma (el cañón se detecta
   solo, porque TRELLIS lo deja a veces hacia -Y y a veces hacia +X), la escala, pone el origen en el agarre y crea el
   punto `Muzzle`. Deja `assets/models/ai_weapon_<arma>.glb`, que el juego prefiere al modelo low-poly.
4. **Revisar a ojo**: TRELLIS puede alucinar un modelo "en cruz" (dos copias del arma giradas 90°). Se nota porque en
   la vista superior sale una cruz y el ancho ≈ el largo. No tiene arreglo limpio: regenerar con otra imagen o semilla.

Estado (2026-12-01): Lancer (`lancer_7`) y Escopeta (`escopeta_8`) listos. Imágenes de referencia elegidas:
`longshot_7` u `longshot_8`, `hammerburst_7`; falta la pistola (FLUX no alcanzó por la cuota). Los crudos van en
`assets/external/raw_weapons/<arma>.glb` y se preparan con `tools/prep_all_weapons.sh`.

### Notas del flujo

- `tools/ai_image_to_3d_v2.py` usa TRELLIS.2 con la sesión de `hf auth login` (cuota de la cuenta, no la anónima).
  TRELLIS.2 no entrega mallas de menos de 100.000 triángulos.
- `tools/prep_ai_weapon.py` reduce la malla a `ARMA_TRIS` (12.000 por defecto) y hornea el color de la original
  en una textura de 1024. De cerca, con luz de estudio, quedan algunas manchas; a tamaño de juego no se notan.
- Cuota gratuita de ZeroGPU: unos 3,5 minutos de GPU al día. Una imagen de FLUX gasta unos 5-10 s y una
  conversión de TRELLIS.2 unos 60-100 s, así que alcanza para **una arma 3D al día** más algunas imágenes.
