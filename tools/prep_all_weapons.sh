#!/bin/bash
# Prepara para el juego todos los modelos crudos de armas (GLB de TRELLIS) que haya en una carpeta.
#
# Uso:  tools/prep_all_weapons.sh [carpeta_con_crudos]     (por defecto assets/external/raw_weapons)
# Espera archivos <arma>.glb (lancer, escopeta, longshot, hammerburst, pistola) y deja
# assets/models/ai_weapon_<arma>.glb, que el juego prefiere sobre los modelos low-poly.
# Después de cada arma hay que MIRAR el resultado (ancho ≈ largo = modelo "en cruz", hay que regenerarlo).
set -e
RAW="${1:-assets/external/raw_weapons}"
cd "$(dirname "$0")/.."
#            arma        largo(m)  agarre(fracción desde la culata)
for spec in "lancer 0.86 0.22" "escopeta 0.57 0.30" "longshot 1.16 0.27" "hammerburst 0.83 0.24" "pistola 0.40 0.18"; do
  set -- $spec
  if [ -f "$RAW/$1.glb" ]; then
    echo "== $1"
    blender --background --python tools/prep_ai_weapon.py -- "$RAW/$1.glb" "assets/models/ai_weapon_$1.glb" "$2" "$3" 2>&1 \
      | grep -E "ORIENTACI|LIGERO|AVISO|DIMENSIONES|OK GLB"
  else
    echo "-- $1: falta $RAW/$1.glb (se queda el modelo low-poly)"
  fi
done
