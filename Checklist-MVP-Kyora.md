# Checklist MVP Kyora

Proyecto Kyora · 29/11/2026

Lista de control del MVP. Marca cada punto con `[x]` cuando esté terminado. Los puntos marcados como **(definir)** necesitan una decisión de Gustavo antes de construirse.

Leyenda de estado: `[ ]` pendiente · `[~]` en progreso · `[x]` terminado

---

## 0. Función principal: instrucciones a la computadora

- [ ] Dar instrucciones a la PC desde el chat o desde el móvil, y que la PC las ejecute.
- [ ] Instrucciones básicas: abrir páginas web, abrir aplicaciones, escribir texto, ver datos del equipo.
- [ ] Confirmar en el móvil que la instrucción se ejecutó (o mostrar el error).
- [ ] Definir la lista inicial de instrucciones permitidas **(definir)**.

## A. Plataforma móvil (Mobile)

### A1. Navegación y estructura
- [ ] Pantalla principal con acceso a: chat, música, comandos de voz, configuración.
- [ ] Definir navegación entre pantallas (gestos, barra inferior o menú) **(definir)**.
- [ ] Definir cómo se abre y cierra cada sección **(definir)**.

### A2. Información general del dispositivo 
- [ ] Mostrar hora y fecha del dispositivo.
- [ ] Mostrar clima.
- [ ] Mini calendario: ver fechas sin crear eventos.
- [ ] Batería (nivel y estado de carga).
- [ ] RAM (uso actual).
- [ ] Otros datos generales del dispositivo **(definir cuáles)**.

### A3. Control de la computadora desde el móvil
- [ ] Abrir páginas web en la PC.
- [ ] Abrir aplicaciones en la PC.
- [ ] Control básico del teclado en la PC.
- [ ] Ver datos e información de la PC (batería, RAM, etc.) desde el móvil.
- [ ] Definir qué otras acciones de control se permiten **(definir)**.

### A4. Chat
- [ ] Lista de conversaciones.
- [ ] Enviar y recibir mensajes.
- [ ] Enviar y ver archivos e imágenes.
- [ ] Ver texto compartido en tiempo real.
- [ ] Diseño visual del chat (ver sección C).

### A5. Música
- [ ] Ver la música que se está reproduciendo en la PC.
- [ ] Recibir en el móvil la música compartida desde la PC.
- [ ] Descargar o enviar música desde el móvil **(definir flujo)**.

### A6. Comandos de voz (sin respuesta por voz)
- [ ] Pantalla de comandos de voz.
- [ ] Listado de comandos disponibles con nombre definido **(definir nombres de comandos)**.
- [ ] Reconocer el comando y mostrar que se detectó (sin respuesta hablada).
- [ ] Sin guía de uso en el MVP.

### A7. Configuración
- [ ] Configuración de cuenta y conexión con la PC.
- [ ] Configuración de la app (tema, idioma, etc.) **(definir)**.

### A8. Contraseñas (Mobile)
- [x] Se conserva (decisión del 28/11). Revisar que siga funcionando tras la limpieza.

---

## B. Plataforma de escritorio (Kyora)

### B1. Navegación y estructura general
- [x] Pantalla principal con una zona central tipo **reactor** que muestra la información.
- [ ] Definir los comandos de navegación (nombre y atajo de cada uno) **(definir)**.
- [x] Definir la animación y forma visual de apertura y cierre de cada sección **(definir)**.
- [ ] Definir cómo se mueven las ventanas dentro del escritorio **(definir)**.
- [ ] Definir cómo se mueven las funciones entre secciones **(definir)**.

### B2. Reactor central (información del dispositivo)
- [x] Hora y fecha.
- [x] Clima.
- [x] Mini calendario para ver fechas sin hacer nada más.
- [x] Batería, RAM y otros datos del equipo.
- [ ] Estado de conexión con el móvil.

### B3. Chat (servidor visual)
- [ ] Unificar el servidor para que el chat funcione igual en PC y móvil.
- [ ] Lista de conversaciones en escritorio.
- [ ] Enviar y recibir mensajes.
- [ ] Enviar y ver imágenes.
- [ ] Enviar y ver documentos.
- [ ] Ver texto compartido en tiempo real.

### B4. Control desde el móvil
- [ ] Recibir órdenes del móvil: abrir páginas web.
- [ ] Recibir órdenes del móvil: abrir aplicaciones.
- [ ] Recibir órdenes del móvil: teclado (definir alcance).
- [ ] Enviar a la PC los datos que pide el móvil (batería, RAM, etc.).

### B5. Música
- [ ] Reproductor de música de YouTube en escritorio.
- [ ] Compartir la música que suena con el móvil.
- [ ] Mostrar la música compartida en el móvil.

### B6. Configuración
- [ ] Configuración de la PC (conexión, comandos, preferencias) **(definir)**.

---

## C. Visual (móvil y escritorio)

- [ ] Estilo de chat: burbujas, colores y fuentes **(definir)**.
- [ ] Vista de imágenes compartidas (miniatura y vista completa).
- [ ] Vista de documentos compartidos (icono, nombre, tamaño, abrir).
- [ ] Vista de texto en tiempo real (cómo se muestra mientras alguien escribe).
- [ ] Vista de música en móvil y en escritorio.
- [ ] Fondos y elementos visuales del escritorio (ya conservados; revisar que sigan funcionando).
- [ ] Modo oscuro y claro **(definir si aplica)**.

---

## D. General (ambas plataformas)

### D1. Conexión entre dispositivos
- [ ] Definir cómo se conectan móvil y PC (misma red, Supabase, u otro) **(definir)**.
- [ ] Estado de conexión visible en ambas plataformas.
- [ ] Reconexión automática.

### D2. Seguridad
- [ ] Cuentas de Kyora Mobile funcionando (sin desarrollo nuevo).
- [ ] Contraseñas guardadas de forma segura (tablas `vault_meta` y `vault_entries`).

### D3. Limpieza previa (de Changes-New-Day)
- [ ] Respaldo del repositorio y de la base de datos.
- [ ] Archivar IA local, avatar y Segundo Cerebro.
- [ ] Quitar KyraFamily, chat familiar y funciones no listadas.
- [ ] Renombrar `Family` a `Platform`.
- [ ] Actualizar `schema.sql` y la limpieza automática.
- [ ] Eliminar tablas y vaciar `cloud/` en Supabase.

---

## E. Preguntas abiertas para Gustavo

1. Navegación móvil: ¿gestos, barra inferior o menú lateral?
2. Comandos de voz: ¿lista de nombres y qué hace cada uno?
3. Control del teclado desde el móvil: ¿solo escribir texto, o también atajos?
4. Música en móvil: ¿solo escuchar lo que suena en la PC, o también descargar?
5. Conexión entre dispositivos: ¿en la misma red o desde cualquier lugar?
6. Modo oscuro: ¿sí o no para el MVP?
7. Instrucciones a la PC: ¿cuál es la lista inicial de instrucciones permitidas?
8. Implementaciones: ¿el `.md` se edita en la app o también a mano en el servidor?

---

## F. Implementaciones y mejoras (sección dentro de Kyora, móvil y PC)

Documentación viva dentro de la app, en Configuración. Muestra lo desarrollado y lo próximo a desarrollar.

- [ ] Guardar el documento en el servidor como `.md` (fuente única, editable desde cualquier dispositivo).
- [ ] Vista visual en el estilo de Kyora: lista de implementaciones con estado, descripción y fecha.
- [ ] Crear, editar y marcar implementaciones desde el móvil y desde la PC.
- [ ] Exportar copia local (`.md`) desde la app.
- [ ] Importar copia local si el servidor no está disponible **(definir)**.
- [ ] Ver el historial de cambios del documento **(definir si aplica)**.

## G. Siguiente fase (fuera del MVP)

- [ ] Funciones adicionales que Gustavo indique más adelante.
