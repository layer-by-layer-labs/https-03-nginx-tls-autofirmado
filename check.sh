#!/usr/bin/env bash
# check.sh — Verificador automático del laboratorio HTTPS-03.
# Se conecta de verdad a tu servidor por TLS e inspecciona el certificado que entrega.
# Compatible con Bash 3.2 (macOS) y Bash 5 (Linux).
# Uso: ./check.sh
set -u

cd "$(dirname "$0")" || exit 2

HOST="${LAB_HOST:-127.0.0.1}"
PUERTO="${LAB_PUERTO:-8443}"
NOMBRE="sitio1.lab.test"
CERT="certs/sitio1.crt"
SERVICIO="web"
MIN_DIAS=30

if [ -t 1 ]; then V=$'\033[32m'; R=$'\033[31m'; A=$'\033[33m'; N=$'\033[0m'; else V=""; R=""; A=""; N=""; fi

aprobadas=0
total=0
TMP="$(mktemp -d)"

# shellcheck disable=SC2317,SC2329  # se invoca desde trap
limpiar() { rm -rf "$TMP"; }
trap limpiar EXIT

ok()    { aprobadas=$((aprobadas + 1)); total=$((total + 1)); echo "${V}✔${N} $1"; }
falla() { total=$((total + 1)); echo "${R}✘${N} $1"; shift; for pista in "$@"; do echo "    ${A}→${N} $pista"; done; }

echo "Laboratorio HTTPS-03 · verificando https://$NOMBRE:$PUERTO (servidor en $HOST)"
echo

# --- Requisitos previos (si fallan, no tiene sentido seguir) -------------------
for herramienta in curl docker openssl; do
  command -v "$herramienta" >/dev/null 2>&1 || { echo "${R}✘${N} $herramienta no está instalado."; exit 2; }
done
docker info >/dev/null 2>&1 || { echo "${R}✘${N} Docker no está en ejecución. Inicia el servicio y reintenta."; exit 2; }
[ -f "$CERT" ] || { echo "${R}✘${N} No existe $CERT. ¿Lo borraste? Recupéralo con: git checkout -- certs"; exit 2; }

# --- 1. El contenedor está en ejecución ----------------------------------------
if docker compose ps --status running --services 2>/dev/null | grep -qx "$SERVICIO"; then
  ok "El contenedor '$SERVICIO' está en ejecución."
else
  falla "El contenedor '$SERVICIO' no está en ejecución." \
        "Arráncalo con: docker compose up -d" \
        "Si se detiene solo, mira por qué con: docker compose logs $SERVICIO"
  echo; echo "Resultado: ${R}NO APROBADO${N} (sin servidor no hay más pruebas posibles)."; exit 1
fi

# --- 2. La configuración es válida (incluye que la clave corresponda al certificado) ---
if docker compose exec -T "$SERVICIO" nginx -t >"$TMP/nginx-t" 2>&1; then
  ok "La configuración de Nginx es válida (nginx -t)."
else
  falla "La configuración de Nginx tiene errores:" \
        "$(grep -m1 -E 'emerg|error' "$TMP/nginx-t")" \
        "Si regeneraste el certificado, ¿generaste también su clave privada (-keyout)?"
fi

# --- 3. Hay un servidor TLS respondiendo en el puerto ---------------------------------
openssl s_client -connect "$HOST:$PUERTO" -servername "$NOMBRE" </dev/null >"$TMP/sclient" 2>&1
if openssl x509 -in "$TMP/sclient" -out "$TMP/servido.crt" 2>/dev/null; then
  ok "El puerto $PUERTO responde por TLS y entrega un certificado."
else
  falla "No se pudo completar un handshake TLS con $HOST:$PUERTO." \
        "Prueba a mano: openssl s_client -connect $HOST:$PUERTO -servername $NOMBRE </dev/null" \
        "¿El contenedor publica el puerto? Revisa: docker compose ps"
  echo; echo "Resultado: ${R}NO APROBADO${N} ($aprobadas/$total pruebas). Sin TLS no hay más pruebas posibles."; exit 1
fi

# --- 4. El certificado que entrega el servidor es el del archivo ------------------------
huella_archivo="$(openssl x509 -in "$CERT" -noout -fingerprint -sha256 2>/dev/null | cut -d= -f2)"
huella_servida="$(openssl x509 -in "$TMP/servido.crt" -noout -fingerprint -sha256 2>/dev/null | cut -d= -f2)"
if [ -n "$huella_archivo" ] && [ "$huella_archivo" = "$huella_servida" ]; then
  ok "El servidor entrega el mismo certificado que hay en $CERT."
else
  falla "El certificado que entrega el servidor NO es el que hay en $CERT." \
        "Nginx lee el certificado al arrancar o al recargar. ¿Lo recargaste tras cambiarlo?" \
        "docker compose exec $SERVICIO nginx -s reload"
fi

# --- 5. El nombre del sitio está en el SAN del certificado -----------------------------
openssl x509 -in "$TMP/servido.crt" -noout -text >"$TMP/texto" 2>/dev/null
san="$(grep -A1 'Subject Alternative Name' "$TMP/texto" | tail -1 | tr -d ' ')"
sujeto="$(openssl x509 -in "$TMP/servido.crt" -noout -subject 2>/dev/null)"
if echo ",$san," | grep -q ",DNS:$NOMBRE,"; then
  ok "El certificado está emitido para $NOMBRE (en el SAN)."
elif [ -z "$san" ] && echo "$sujeto" | grep -q "$NOMBRE"; then
  falla "El nombre está solo en el CN y el certificado no tiene SAN (subjectAltName)." \
        "curl todavía acepta el CN, pero los navegadores lo ignoran desde hace años." \
        "Incluye el nombre en la extensión subjectAltName al generar el certificado."
else
  falla "El certificado no está emitido para $NOMBRE (nombres en el SAN: ${san:-ninguno})." \
        "Inspecciónalo: openssl x509 -in $CERT -noout -subject -ext subjectAltName" \
        "Un cliente compara el nombre que pidió con los nombres del certificado."
fi

# --- 6. El certificado está vigente y no vence pronto -------------------------------------
if openssl x509 -in "$TMP/servido.crt" -noout -checkend $((MIN_DIAS * 86400)) >/dev/null 2>&1; then
  ok "El certificado está vigente al menos $MIN_DIAS días más."
else
  falla "El certificado ya venció o vence en menos de $MIN_DIAS días." \
        "Revisa sus fechas: openssl x509 -in $CERT -noout -dates" \
        "Al generarlo, la opción -days fija su duración."
fi

# --- 7. Un cliente que verifica el certificado se conecta y recibe el sitio ---------------
# --cacert: confiamos explícitamente en ESTE certificado autofirmado (nadie más lo respalda).
# --resolve: usa el nombre real sin tocar DNS ni /etc/hosts. --noproxy: conexión directa.
codigo="$(curl -sS --noproxy '*' --max-time 5 --cacert "$CERT" \
          --resolve "$NOMBRE:$PUERTO:$HOST" -o "$TMP/body" -D "$TMP/headers" \
          -w '%{http_code}' "https://$NOMBRE:$PUERTO/" 2>"$TMP/curl-err")"
bloque="$(grep -i '^x-bloque:' "$TMP/headers" 2>/dev/null | tr -d '\r' | awk '{print $2}')"
if [ "$codigo" = "200" ] && [ "$bloque" = "sitio1" ] && grep -q "$NOMBRE" "$TMP/body"; then
  ok "curl verifica el certificado y recibe el sitio por HTTPS (200)."
else
  falla "curl no pudo establecer una conexión HTTPS verificada con $NOMBRE." \
        "Error de curl: $(head -1 "$TMP/curl-err" 2>/dev/null | sed 's/^curl: //')" \
        "Reprodúcelo: curl -v --cacert $CERT --resolve $NOMBRE:$PUERTO:$HOST https://$NOMBRE:$PUERTO/"
  if [ "$huella_archivo" != "$huella_servida" ]; then
    echo "    ${A}→${N} curl confía en el certificado del archivo, pero el servidor entrega otro (ver prueba 4)."
  fi
fi

echo
if [ "$aprobadas" -eq "$total" ]; then
  echo "Resultado: ${V}APROBADO${N} ($aprobadas/$total pruebas)."
  echo
  echo "¿Te sirvió? Así ayudas a que el proyecto siga:"
  echo "  ⭐ Dale una estrella al repositorio (así otros lo encuentran)."
  echo "  ▶ Suscríbete para los próximos laboratorios: https://www.youtube.com/@oscarmondragon1294?sub_confirmation=1"
  echo "  📚 Todos los laboratorios: https://github.com/layer-by-layer-labs"
  exit 0
else
  echo "Resultado: ${R}NO APROBADO${N} ($aprobadas/$total pruebas). Corrige y vuelve a ejecutar ./check.sh"
  exit 1
fi
