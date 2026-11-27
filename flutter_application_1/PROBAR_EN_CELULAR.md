# Probar la app en tu celular (con backend y MySQL)

## 1. Backend y MySQL en tu PC

- En la PC, abre una terminal en la carpeta del backend:
  ```bash
  cd backend_api
  npm start
  ```
- Debe aparecer: `API Elexis escuchando en puerto 3000` y MySQL debe estar corriendo con la base `elexis_db`.

## 2. IP de tu PC en la red WiFi

- **Windows (PowerShell):** `ipconfig` y busca "Adaptador de LAN inalámbrica" → **Dirección IPv4** (ej. `192.168.1.100`).
- **O:** Configuración → Red e Internet → Wi‑Fi → tu red → Propiedades → "Dirección IPv4".

Anota esa IP (ej. `192.168.1.100`).

## 3. Celular en la misma red

- Conecta el celular al **mismo Wi‑Fi** que la PC (no datos móviles).

## 4. Instalar la app en el celular

- Conecta el celular por USB (modo desarrollador y depuración USB activados).
- En la terminal, desde la carpeta del proyecto Flutter:
  ```bash
  cd flutter_application_1
  flutter run
  ```
- Elige tu dispositivo cuando Flutter pregunte. La app se instalará y abrirá en el celular.

## 5. Configurar la URL del servidor en la app

- En la app: **Perfil** (pestaña inferior).
- Toca **"URL del servidor (API)"**.
- Escribe la URL de tu backend, por ejemplo:
  - `http://192.168.1.100:3000`  
  (sustituye `192.168.1.100` por la IP de tu PC).
- Pulsa **Guardar**.

## 6. Probar la conexión

- En Perfil, toca **"Probar conexión con el servidor"**.
- Si todo está bien verás: **"Conexión correcta. API y base de datos MySQL OK."**
- Si falla, revisa:
  - Backend encendido (`npm start`).
  - MySQL encendido y base `elexis_db` creada.
  - Celular y PC en el mismo Wi‑Fi.
  - IP correcta (sin `localhost`; usar la IP de la PC).
  - Firewall de Windows: permitir puerto 3000 para redes privadas.

## 7. Firewall (si no conecta)

- En Windows: Firewall de Windows Defender → Configuración avanzada → Reglas de entrada → Nueva regla → Puerto → TCP 3000 → Permitir. Aplica a redes privadas.
