# Misiones en JSON

Cada misión es un archivo `.json`. El juego las busca en dos carpetas:

| Carpeta | Para qué |
|---|---|
| `res://missions/` (en el proyecto: `missions/`) | Las misiones que vienen con el juego |
| `user://missions/` | Las tuyas. Se crea sola; en la pantalla de misiones hay un botón **Abrir la carpeta de misiones** |

La pantalla de misiones lista todas, muestra su historia y detalles, tiene un botón **Ver JSON** con el texto
original del archivo y marca en rojo las que tienen errores, con la lista de problemas. Para ver un cambio
basta con volver a abrir la pantalla de misiones (se leen al iniciar el juego).

> **Juego exportado:** los `.json` no son recursos de Godot. En *Exportar → Recursos* añade
> `missions/*.json` al filtro de archivos que no son recursos, o no se incluirán.

## Formato

```json
{
  "id": "337d810d-c645-4311-a8a4-da3cb3e26f0c",
  "nombreMision": "Tormenta del desierto",
  "escenario": "Desierto",
  "historia": "Una tormenta de arena cubre el paso de las dunas...",
  "objetivo": "Elimina a toda la columna enemiga.",
  "tableroWidth": 30,
  "tableroHeight": 50,
  "dificultad": "Normal",
  "obstaculos": { "altos": 26, "bajos": 38 },
  "cuadrilla": [
    { "nombre": "Diaz", "clase": "Soldado", "arma": "Lancer" },
    { "nombre": "Kait", "clase": "Francotirador", "arma": "Longshot" }
  ],
  "enemigos": [
    { "clase": "Pesado", "arma": "Escopeta", "cantidad": 2 },
    { "clase": "Soldado", "arma": "Lancer", "cantidad": 3 }
  ]
}
```

| Campo | Obligatorio | Descripción |
|---|---|---|
| `id` | sí | Un GUID único por misión |
| `nombreMision` | sí | Nombre que se muestra |
| `escenario` | no (Desierto) | `Desierto`, `Cantera`, `Instalación` o `Noche`: cambia el terreno, la luz y la niebla |
| `historia` | no | Texto de contexto |
| `objetivo` | no | Texto del objetivo (hoy todas las misiones se ganan eliminando a los enemigos) |
| `tableroWidth`, `tableroHeight` | sí | Tamaño en casillas, entre 8 y 80 |
| `dificultad` | no (Normal) | `Fácil`, `Normal` o `Difícil`: define la inteligencia de la IA y la vida de los enemigos |
| `obstaculos` | no | `{ "altos": n, "bajos": n }`; se reparten al azar y siempre quedan conectados. En un tablero de 14×9 también acepta `{ "clasico": true }` |
| `cuadrilla` | no | Tus soldados. **Si la dejas vacía (`[]`), el jugador elige su escuadra** antes de empezar |
| `tamanoCuadrilla` | no (3) | Con `cuadrilla` vacía: cuántos soldados elige el jugador (1 a 8) |
| `enemigos` | sí | Lista de enemigos; `cantidad` (por defecto 1) repite la entrada |

**Clases:** `Soldado`, `Francotirador`, `Pesado`, `Explorador`, `Apoyo`.
**Armas:** `Lancer`, `Escopeta`, `Longshot`, `Hammerburst`, `Pistola`.
Mayúsculas y tildes no importan (`soldado`, `dificil` y `Difícil` valen igual). `nombre` es opcional.

## Despliegue
Cada bando aparece en un extremo del tablero, en una o varias filas: en uno apaisado (más ancho que alto)
tú a la izquierda y el enemigo a la derecha; en uno alargado, tú abajo (cerca de la cámara) y el enemigo arriba.
Las zonas de despliegue quedan libres de obstáculos.

## Validación
Si algo está mal (clase desconocida, tablero demasiado pequeño, demasiados obstáculos o unidades...), la misión
queda marcada como inválida y la pantalla de misiones explica qué corregir.

## Campañas (misiones encadenadas)

Una campaña es otro `.json`, en `campaigns/` (incluidas) o en `user://campaigns/` (las tuyas), con una lista
ordenada de los `id` de las misiones:

```json
{
  "id": "d037b045-5810-4023-9687-b8a69a5438dd",
  "nombre": "Operación Dunas Rojas",
  "descripcion": "Una campaña de siete misiones...",
  "misiones": [
    "8d102543-b955-4196-89ee-ddbcfc2d0456",
    "337d810d-c645-4311-a8a4-da3cb3e26f0c"
  ]
}
```

- Las misiones se juegan **en orden**: ganar una desbloquea la siguiente. El progreso se guarda en `campaign.cfg`
  (en la carpeta de datos del juego) y el botón **Reiniciar progreso** lo borra (pide confirmación con un segundo clic).
- La pantalla de misiones tiene dos modos: **Campaña** y **Misiones sueltas**. Las sueltas se pueden jugar todas
  desde el principio y no cuentan para el progreso.
- Una misma misión puede estar en varias campañas. Si una campaña tiene errores (un `id` que no existe, una misión
  inválida o repetida) no se puede jugar y se explica qué corregir.

## Briefing y epílogo
- Al elegir una misión se abre su **briefing**: nombre, historia, objetivo, cuadrilla, enemigos y un esquema del
  despliegue. Desde ahí se empieza (o se vuelve atrás). Si la misión deja elegir la escuadra, ese paso va después.
- Al ganar, la pantalla de fin muestra el **epílogo** de la misión (campo `"epilogo"` del JSON de la misión, opcional)
  y, en campaña, el botón **Siguiente misión**. Tras la última se anuncia que la campaña está completada.
