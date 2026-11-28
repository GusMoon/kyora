"""La asistente con IA local (Ollama): todo pasa en esta PC, sin internet ni cuentas.

- `client.py`    habla con Ollama (HTTP en 127.0.0.1) y va entregando la respuesta.
- `prompts.py`   quién es la asistente y cómo se le pide cada tarea.
- `documents.py` lee archivos para analizarlos y guarda respuestas como Word o Markdown.
- `service.py`   la conversación: historial, archivo adjunto, tareas y guardado.

Probarla: `python -m kyora.ai` (o `Scripts\\Kyora\\probar_ia.bat`).
"""
