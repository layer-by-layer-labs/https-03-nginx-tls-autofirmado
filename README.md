# HTTPS-03 · El sitio carga por HTTPS, pero ningún cliente confía en él

[![Probar laboratorio](https://github.com/layer-by-layer-labs/https-03-nginx-tls-autofirmado/actions/workflows/test-lab.yml/badge.svg)](https://github.com/layer-by-layer-labs/https-03-nginx-tls-autofirmado/actions/workflows/test-lab.yml)

> Serie **HTTPS en Linux: del servidor vacío al sitio seguro** · Unidad 03
> 1 · 🎬 [Vídeo conceptual](https://youtu.be/gSfucu9vAAA) → 2 · 🧪 este laboratorio → 3 · 🛠️ [Solución](https://youtu.be/WgeW8MqpG8w) ⚠️ mírala después de intentarlo

Tu servidor ya publica `sitio1.lab.test` por **HTTPS**, con un certificado autofirmado. El cifrado funciona, pero cualquier cliente que verifique el certificado se niega a conectarse. Tu trabajo es **averiguar por qué** y corregirlo.

Unidad anterior: [HTTPS-02 · dos sitios en un servidor](https://github.com/layer-by-layer-labs/https-02-nginx-virtual-hosts).

## Objetivos de aprendizaje

Al terminar podrás:

1. Explicar qué contiene un certificado: clave pública, nombres, fechas de vigencia y firma.
2. Distinguir **cifrar** de **autenticar**: por qué un certificado autofirmado cifra, pero nadie lo respalda.
3. Inspeccionar el certificado que entrega un servidor con `openssl s_client` y `openssl x509`.
4. Generar un certificado autofirmado correcto con `openssl req`, con el nombre en el **SAN**.
5. Aplicar el cambio en Nginx y comprobar la conexión con un cliente que verifica (`curl --cacert`).

## Requisitos previos

- **Ubuntu 24.04 LTS** (máquina virtual o nativo) con Docker, Docker Compose v2, `git`, `curl` y `openssl`. Otros sistemas pueden funcionar, pero no tienen soporte.
- Haber hecho las unidades HTTPS-01 y HTTPS-02, o saber qué son un server block y el encabezado `Host`.

## Puesta en marcha

```bash
git clone https://github.com/layer-by-layer-labs/https-03-nginx-tls-autofirmado.git
cd https-03-nginx-tls-autofirmado
docker compose up -d        # arranca Nginx en segundo plano
docker compose ps           # el servicio "web" debe aparecer como "running"
```

El servidor escucha por HTTPS en `127.0.0.1:8443`, accesible solo desde tu equipo.

> ⚠️ La clave privada de `certs/` es **pública** porque forma parte del laboratorio. Nunca subas a un repositorio la clave privada de un servidor real.

## La misión

Conéctate al sitio como lo haría un cliente que **sí** verifica el certificado. Como es autofirmado, le decimos a `curl` que confíe en ese certificado concreto con `--cacert`. Con `--resolve` usamos el nombre real sin tocar DNS ni el archivo `hosts`:

```bash
curl --cacert certs/sitio1.crt --resolve sitio1.lab.test:8443:127.0.0.1 https://sitio1.lab.test:8443/
```

Debería mostrar *"Bienvenido a sitio1.lab.test por HTTPS"*, pero `curl` se niega. Con `-k` (no verificar) sí funciona: el cifrado está bien, la confianza no. **Diagnostica la causa y corrígela.**

### Herramientas que te ayudarán

| Pregunta | Comando |
|---|---|
| ¿Qué error da el cliente? | `curl -v --cacert certs/sitio1.crt --resolve sitio1.lab.test:8443:127.0.0.1 https://sitio1.lab.test:8443/` |
| ¿Qué certificado entrega el servidor? | `openssl s_client -connect 127.0.0.1:8443 -servername sitio1.lab.test </dev/null` |
| ¿Para qué nombres y fechas es el certificado? | `openssl x509 -in certs/sitio1.crt -noout -subject -ext subjectAltName -dates` |
| ¿Cómo genero un certificado autofirmado? | `openssl req -x509 -newkey rsa:2048 -nodes …` (consulta `man openssl-req`) |
| ¿Es válida la configuración? | `docker compose exec web nginx -t` |
| ¿Cómo aplico el cambio? | `docker compose exec web nginx -s reload` |

La configuración está en `nginx/conf.d/` (y es correcta) y el certificado con su clave en `certs/`.

## Verifica tu trabajo

```bash
./check.sh
```

El verificador se conecta por TLS a tu servidor, inspecciona el certificado que entrega y lo prueba con un cliente que verifica. Te dice qué falla, con pistas pero sin la solución.

### Criterios de aprobación

| # | Prueba |
|---|---|
| 1 | El contenedor `web` está en ejecución |
| 2 | `nginx -t` no reporta errores (incluye que la clave corresponda al certificado) |
| 3 | El puerto 8443 responde por TLS |
| 4 | El servidor entrega el mismo certificado que hay en `certs/sitio1.crt` |
| 5 | El certificado está emitido para `sitio1.lab.test`, **en el SAN** |
| 6 | El certificado está vigente al menos 30 días más |
| 7 | `curl` verifica el certificado y recibe el sitio por HTTPS |

Apruebas cuando ves `Resultado: APROBADO (7/7 pruebas)`.

## Preguntas de comprobación

<details><summary>1. Con curl -k el sitio carga. ¿Significa que la conexión es segura?</summary>

Está cifrada, pero no autenticada. `-k` desactiva la verificación: cualquiera podría haberse interpuesto con otro certificado y `curl` no lo notaría. Cifrar sin saber con quién hablas protege poco.
</details>

<details><summary>2. ¿Por qué un certificado autofirmado sirve en este laboratorio pero no en un sitio público?</summary>

Porque aquí confiamos en él a mano (`--cacert`). Un navegador ajeno no tiene forma de saber que es tuyo: nadie lo firmó por ti. Para eso existen las autoridades certificadoras, el tema de la próxima unidad.
</details>

<details><summary>3. Si generas el certificado con el nombre solo en el CN, curl lo acepta, pero check.sh no. ¿Por qué?</summary>

`curl` todavía consulta el CN cuando el certificado no trae SAN. Los navegadores dejaron de hacerlo hace años y solo miran el SAN (`subjectAltName`). Un certificado correcto hoy lleva sus nombres en el SAN.
</details>

<details><summary>4. Regeneraste el certificado y el servidor sigue entregando el viejo. ¿Qué pasó?</summary>

Nginx carga el certificado al arrancar o al recargar. Mientras no ejecutes `nginx -s reload`, sigue usando el que tenía en memoria.
</details>

## Reto adicional

Genera un certificado válido para **dos** nombres, `sitio1.lab.test` y `www.sitio1.lab.test`, y comprueba con `curl --resolve` que los dos nombres se verifican.

## Solución

La solución de referencia está en [`solucion/`](solucion/). Intenta resolverlo antes de abrirla: el valor del laboratorio está en el diagnóstico.

## Limpieza

```bash
docker compose down
```

## Licencia

- Código y configuraciones: [MIT](LICENSE).
- Textos y documentación: [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.es).

© 2026 Oscar H. Mondragón · [layer-by-layer-labs](https://github.com/layer-by-layer-labs)
