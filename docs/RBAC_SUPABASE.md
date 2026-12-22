# RBAC y aislamiento por organización (Supabase)

## Roles

| Rol | Alcance |
|---|---|
| propietario | Titular único activo de la organización. Control agrícola, equipo, auditoría y transferencia verificada. |
| administrador | Gestión agrícola y del equipo. No puede asignar ni cambiar al propietario. |
| tecnico | Consulta agrícola e inventario; gestión de actividades e insumos de actividad. |
| productor | Consulta de fichas y parcelas vinculadas a su usuario, alta de actividades propias; el backend acepta edición de actividades creadas por ese usuario en su parcela. |

La base utiliza códigos en español. `miembros_roles.codigo_rol` se comprueba mediante FK compuesta con `roles`, índice único por miembro y un índice parcial único por organización para propietario. Una restricción diferida verifica que el propietario permanezca activo al finalizar la transacción. Las cuentas sin correo confirmado no pueden ejecutar las operaciones del equipo o sincronización.

## Flujos y contratos

- **Registro público** mediante Supabase Auth `signUp`: datos de nombre y usuario. El trigger `privado.crear_perfil` crea usuario, organización y propietario atómicamente. Se ignoran campos no reconocidos como rol y organización.
- **Registro por invitación**: `signUp` con `invitation_code`, o RPC `agro_aceptar_invitacion(p_codigo)` con un JWT de cuenta confirmada. Código aleatorio de 192 bits, hash SHA-256 almacenado, vigencia 24 h, uso único, vínculo de correo opcional. Se comprueba la autorización actual del creador al canjearlo.
- **Equipo**: `agro_equipo(p_org)` devuelve usuarios de la organización del solicitante. El correo se limita a la cuenta propia y a propietario/administrador. Otros miembros ven identidad de equipo y rol.
- **Invitación**: `agro_invitar(p_org,p_rol,p_correo)` valida rol del actor en la base y autoriza solo roles no propietarios. Flutter copia el código para compartirlo individualmente.
- **Cambiar rol**: `agro_cambiar_rol(p_org,p_miembro,p_rol)` verifica pertenencia, actor, rol destino y bloquea propietario y autoasignación.
- **Vincular productor**: `agro_vincular_productor(p_org,p_productor,p_usuario)` vincula explícitamente una ficha agrícola con un miembro productor de la organización. Sin vínculo, no hay datos de productor accesibles.
- **Transferencia**: Edge Function `team-transfer` recibe `p_org`, `p_miembro` y contraseña actual. Se verifica JWT mediante Auth, verifica contraseña de nuevo, exige nivel AAL2 si el usuario tiene MFA verificado y aplica límite de intentos. Solamente `service_role` puede llamar a `agro_transferir_propiedad`, que verifica la propiedad y ejecuta ambos cambios en transacción. La sesión auxiliar se cierra localmente.

Las RPC operativas usan `auth.uid()` verificado y consultan el rol real, sin aceptar identidad ni permisos del APK. RLS también se aplica a consultas REST directas. La cola inicial/pull/push utiliza filtros de organización y registro, con autoría del servidor para las actividades. Los eventos de sincronización, inventario, cambios de roles, invitaciones, vínculos y transferencia se auditan con actor, fecha y dirección IP cuando el gateway la proporciona; la tabla rechaza modificaciones y borrados.

## Flutter y offline

La sesión se guarda en almacenamiento seguro; el caché se aísla por organización, usuario y categoría de privilegio. El productor usa adicionalmente la versión de alcance, invalidada al cambiar vínculos o dependencias entre propietarios de registros. Las operaciones agrícolas autorizadas permiten trabajar offline. Los cambios de membresía, roles e invitación requieren Internet. Cuando se verifica que el rol o alcance cambió, la app invalida el acceso offline y pide otra sesión. El backend no acepta privilegios locales; la revocación no puede llegar a un dispositivo desconectado hasta volver a tener red, por lo que la ventana del acceso offline es limitada y los datos no se gestionan a partir de credenciales sin conexión indefinida.

La app actual no contiene un módulo financiero. Cualquier futura tabla financiera deberá usar la misma FK de organización, RLS, permisos específicos y auditoría inmutable antes de exponerse.

## Pruebas

`database/supabase/tests/team_rbac_regresion.sql` y `sync_rbac_regresion.sql` crean fixtures dentro de transacciones que terminan en rollback. Cubren alta pública, código de invitación y correo, reuso/caducidad, escalada y transferencia, propietario único, RLS y datos propios del productor. Los tests no envían emails ni modifican cuentas reales.

## Lectura compartida e historial

El propietario y el administrador reciben el mismo catálogo de la organización seleccionada, con independencia del usuario que ejecutó cada operación. El listado de catálogos está separado en registros activos y el filtro **Dados de baja**, que conserva el historial sin contabilizarlo como activo ni habilitar edición. Al iniciar sesión con red se reconcilia el catálogo completo; los cambios incrementales se consultan aproximadamente cada cinco segundos mientras la app está conectada. Una operación local rechazada permanece en la cola, pero no impide descargar los cambios de los demás integrantes. La organización activa se muestra en el encabezado de la aplicación.

`database/supabase/tests/equipo_compartido_regresion.sql` comprueba las altas de seis tipos de recursos realizadas por administrador y su visibilidad por propietario, y el rechazo de accesos a otra organización.
