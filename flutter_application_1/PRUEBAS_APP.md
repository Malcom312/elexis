# Cómo probar que la app funciona bien

## Antes de empezar

1. **Backend y MySQL**
   - MySQL encendido, base `elexis_db` creada.
   - En `backend_api`: tener `.env` con usuario/contraseña y ejecutar `npm start`.

2. **Ejecutar la app**
   - Emulador o celular conectado por USB.
   - En la carpeta del proyecto Flutter: `flutter run`.

---

## Checklist de pruebas

### 1. Arranque e inicio de sesión
- [ ] La app abre y muestra la pantalla de selección de cuenta (logo E-Lexis).
- [ ] Puedes **crear una cuenta** (nombre, correo, opcional foto) y se guarda.
- [ ] O **iniciar con Google** y entrar con esa cuenta.
- [ ] Al elegir una cuenta o crear una nueva, aparece el **Dashboard** (bienvenida y guía).

### 2. Dashboard
- [ ] Se ve el texto "Bienvenido/a, [tu nombre]" (o "Bienvenido/a").
- [ ] Aparecen las secciones: "¿Qué tiene la app?" y "¿Cómo funciona?".
- [ ] El botón **Empezar** te lleva a la pantalla principal (Cursos / Estadísticas / Perfil).

### 3. Cursos
- [ ] Pestaña **Cursos**: se ve la lista (vacía al inicio).
- [ ] Botón **+** abre el diálogo "Crear curso"; al crear uno, aparece en la lista.
- [ ] Al tocar un curso, entras al detalle (lista de estudiantes).
- [ ] Puedes **agregar estudiante** (nombre, edad, grado) y se muestra en la lista.
- [ ] Al tocar un estudiante, entras a su detalle (foto, analizar, historial).

### 4. Análisis (estudiante)
- [ ] En detalle del estudiante puedes elegir **cámara** o **galería** para una imagen.
- [ ] Con imagen seleccionada, **Analizar** hace el proceso y muestra un resultado.
- [ ] El análisis queda en el historial de la pantalla.
- [ ] **Generar PDF** abre la vista de impresión/PDF.

### 5. Estadísticas
- [ ] Pestaña **Estadísticas**: si hay análisis, se ve el gráfico por categorías.
- [ ] Si no hay datos, se muestra "No hay datos aún".
- [ ] **Actualizar** vuelve a cargar los datos.

### 6. Perfil
- [ ] Pestaña **Perfil**: se ven nombre, correo y foto (si la hay).
- [ ] **Guardar cambios** actualiza el perfil.
- [ ] **URL del servidor (API)**: puedes ver y cambiar la URL (para celular: IP de tu PC, ej. `http://192.168.1.100:3000`).
- [ ] **Probar conexión con el servidor**: con el backend encendido y URL correcta, debe mostrar "Conexión correcta. API y base de datos MySQL OK."
- [ ] **Dashboard / Guía de uso** abre la misma guía que al entrar.
- [ ] **Tema oscuro** cambia el modo claro/oscuro.
- [ ] **Cerrar sesión** vuelve a la pantalla de selección de cuenta.

### 7. Conexión con el backend (opcional)
- [ ] Con backend encendido y en Perfil → **Probar conexión**: mensaje de éxito.
- [ ] Si usas celular: en Perfil configuras la URL con la IP de tu PC (mismo Wi‑Fi) y vuelves a probar conexión.

---

## Si algo falla

- **La app no arranca:** `flutter clean` y luego `flutter pub get` y `flutter run`.
- **Error de Firebase:** Revisa que `google-services.json` (Android) / `GoogleService-Info.plist` (iOS) estén en el proyecto.
- **"Probar conexión" falla:** Backend encendido (`npm start` en `backend_api`), MySQL encendido, URL correcta (en celular: IP de la PC, mismo Wi‑Fi). Revisa firewall (puerto 3000).
