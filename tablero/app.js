/* Tablero web · Telecom · SI807U G6
   Lee solo funciones tablero_* de la base con la sesión del usuario; la seguridad por filas decide qué regiones ve. */
'use strict';
const sb = window.supabase.createClient(window.TABLERO_CONFIG.supabaseUrl, window.TABLERO_CONFIG.supabaseKey);
const $ = (s) => document.querySelector(s);
const UMBRAL = { k3: 77.89, k4: -0.0468, k5: 57.20, k6: 0.0232 };
const NOMBRE = { 'SEG-LIMA': 'Lima', 'SEG-NORTE': 'Norte', 'SEG-SUR': 'Sur', 'SEG-CENTRO': 'Centro', 'SEG-ORIENTE': 'Oriente' };
const S = { sesion: null, meta: null, vista: 'resumen', filtros: {}, filasActuales: [], graficos: [] };

const num = (v, d = 2) => v == null ? '—' : Number(v).toLocaleString('es-PE', { minimumFractionDigits: d, maximumFractionDigits: d });
const pct = (v, d = 2) => v == null ? '—' : (Number(v) * 100).toLocaleString('es-PE', { minimumFractionDigits: d, maximumFractionDigits: d }) + ' %';
const mesTxt = (m) => { const [y, mo] = String(m).slice(0, 7).split('-'); return ['ene','feb','mar','abr','may','jun','jul','ago','sep','oct','nov','dic'][+mo - 1] + '-' + y; };
const fecha = (t) => t ? new Date(t).toLocaleString('es-PE', { timeZone: 'America/Lima', dateStyle: 'short', timeStyle: 'short' }) : '—';
const seg = (s) => NOMBRE[s] || s;
const esc = (t) => String(t ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));

async function rpc(nombre, args) {
  const { data, error } = await sb.rpc(nombre, args || {});
  if (error) throw new Error(error.message);
  return data;
}

/* ---------- sesión ---------- */
async function iniciar() {
  const { data } = await sb.auth.getSession();
  await pintarSesion(data.session);
  sb.auth.onAuthStateChange((_e, s) => { setTimeout(() => pintarSesion(s), 0); });
}
let pintando = false;
async function pintarSesion(session) {
  if (pintando) return; pintando = true;
  try {
    ['#pantalla-ingreso', '#pantalla-sin-perfil', '#app', '#usuario'].forEach((x) => $(x).classList.add('oculto'));
    if (!session) { $('#pantalla-ingreso').classList.remove('oculto'); return; }
    S.sesion = await rpc('tablero_sesion');
    $('#usuario').classList.remove('oculto');
    $('#u-email').textContent = S.sesion.email || '';
    $('#u-perfil').textContent = S.sesion.perfil ? (S.sesion.perfil === 'p4_supervisor' ? 'Supervisor' : 'Restringido') + ' · ' + S.sesion.segmentos.map(seg).join(', ') : 'Sin perfil';
    if (!S.sesion.perfil) { $('#sp-uid').textContent = S.sesion.user_id; $('#pantalla-sin-perfil').classList.remove('oculto'); return; }
    S.meta = await rpc('tablero_meta');
    pintarCinta();
    $('#app').classList.remove('oculto');
    await abrir(S.vista);
  } catch (e) { alert('Error: ' + e.message); }
  finally { pintando = false; }
}
$('#form-ingreso').addEventListener('submit', async (ev) => {
  ev.preventDefault(); $('#msg-ingreso').textContent = '';
  const { error } = await sb.auth.signInWithPassword({ email: $('#in-email').value.trim(), password: $('#in-clave').value });
  if (error) $('#msg-ingreso').textContent = error.message === 'Invalid login credentials' ? 'Correo o contraseña incorrectos.' : error.message;
});
$('#btn-registro').addEventListener('click', async () => {
  $('#msg-ingreso').textContent = '';
  const email = $('#in-email').value.trim(), password = $('#in-clave').value;
  if (!email || password.length < 8) { $('#msg-ingreso').textContent = 'Escribe un correo y una contraseña de al menos 8 caracteres.'; return; }
  const { data, error } = await sb.auth.signUp({ email, password, options: { emailRedirectTo: location.origin } });
  if (error) { $('#msg-ingreso').textContent = error.message; return; }
  $('#msg-ingreso').style.color = 'var(--ok)';
  $('#msg-ingreso').textContent = data.session ? 'Cuenta creada.' : 'Cuenta creada. Revisa tu correo para confirmarla y luego ingresa.';
});
$('#btn-salir').addEventListener('click', () => sb.auth.signOut());

/* ---------- cinta de metadatos (visible en todas las vistas) ---------- */
function pub(tarea) { return (S.meta.publicaciones || []).find((p) => p.tarea === tarea) || {}; }
function alertasAbiertas() { return (S.meta.alertas || []).filter((a) => a.estado === 'ABIERTA'); }
function pintarCinta() {
  const c = S.meta.corte, m1 = pub('M1'), m2 = pub('M2'), ab = alertasAbiertas();
  $('#cinta').innerHTML =
    `<span>Corte <b>${esc(c.corte_id)}</b> · publicado ${fecha(c.publicado_en)}</span>` +
    `<span>M1 <b>${esc(m1.modelo_id)}</b> · ${esc(m1.horizonte)} · generado ${fecha(m1.generado)} · cobertura ${num(m1.filas_publicadas, 0)} filas (12 sedes × 3 horizontes)</span>` +
    `<span>M2 <b>${esc(m2.modelo_id)}</b> · ${esc(m2.horizonte)} · generado ${fecha(m2.generado)} · cobertura ${num(m2.filas_publicadas, 0)} clientes</span>` +
    `<span>Instante de predicción ${esc(String(m1.instante_prediccion || '').replace('T', ' ').slice(0, 16))}</span>` +
    `<span class="${ab.length ? 'mal' : ''}">Alertas abiertas: ${ab.length}</span>`;
}

/* ---------- navegación ---------- */
document.querySelectorAll('.pestanas button').forEach((b) => b.addEventListener('click', () => abrir(b.dataset.vista)));
async function abrir(v) {
  S.vista = v; S.filasActuales = [];
  document.querySelectorAll('.pestanas button').forEach((b) => b.classList.toggle('activa', b.dataset.vista === v));
  S.graficos.forEach((g) => g.destroy()); S.graficos = [];
  $('#vista').innerHTML = '<div class="tarjeta">Cargando…</div>';
  try { await VISTAS[v](); } catch (e) { $('#vista').innerHTML = `<div class="tarjeta aviso rojo">No se pudo cargar: ${esc(e.message)}</div>`; }
}
function opcionesSegmento(id, conTodos) {
  const ops = (conTodos ? ['<option value="">Todas mis regiones</option>'] : []).concat(S.sesion.segmentos.map((s) => `<option value="${s}">${seg(s)}</option>`));
  return `<select id="${id}">${ops.join('')}</select>`;
}
function botones(vista) {
  return `<button class="secundario" data-accion="csv">Exportar CSV</button><button class="secundario" data-accion="registrar">Registrar selección</button>`;
}
function enlazarBotones(vista, filasFn, nombreFn) {
  $('#vista').querySelectorAll('[data-accion="csv"]').forEach((b) => b.onclick = () => exportar(vista, filasFn(), nombreFn()));
  $('#vista').querySelectorAll('[data-accion="registrar"]').forEach((b) => b.onclick = () => registrar(vista, filasFn().length));
}

/* ---------- exportación y registro ---------- */
function exportar(vista, filas, nombre) {
  if (!filas.length) { alert('No hay filas para exportar con estos filtros.'); return; }
  const cols = Object.keys(filas[0]);
  const csv = [cols.join(',')].concat(filas.map((r) => cols.map((c) => { const v = r[c] == null ? '' : String(r[c]); return /[",\n]/.test(v) ? '"' + v.replace(/"/g, '""') + '"' : v; }).join(','))).join('\n');
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob(['﻿' + csv], { type: 'text/csv;charset=utf-8' }));
  a.download = `${nombre}_${S.meta.corte.corte_id}_${new Date().toISOString().slice(0, 16).replace(/[:T]/g, '-')}.csv`;
  a.click();
  rpc('tablero_registrar', { p_vista: vista + ':exportacion', p_filtros: { ...S.filtros, archivo: a.download }, p_filas: filas.length, p_nota: 'exportación CSV' }).catch(() => {});
}
function registrar(vista, filas) {
  const filtros = { vista, corte: S.meta.corte.corte_id, ...S.filtros };
  $('#reg-filtros').textContent = JSON.stringify(filtros, null, 1) + `\nFilas en pantalla: ${filas}`;
  $('#reg-nota').value = '';
  const dlg = $('#dlg-registro');
  dlg.onclose = async () => {
    if (dlg.returnValue !== 'ok') return;
    try { const id = await rpc('tablero_registrar', { p_vista: vista, p_filtros: filtros, p_filas: filas, p_nota: $('#reg-nota').value }); alert('Selección registrada (uso ' + id + ').'); }
    catch (e) { alert('No se pudo registrar: ' + e.message); }
  };
  dlg.showModal();
}

/* ---------- vistas ---------- */
const VISTAS = {};

VISTAS.resumen = async () => {
  const kpi = await rpc('tablero_kpi');
  const meses = [...new Set(kpi.map((r) => r.mes))].sort();
  $('#vista').innerHTML = `<div class="tarjeta">
    <h2>Seis KPI por región</h2>
    <p class="nota">Valores observados del corte ${esc(S.meta.corte.corte_id)}. En rojo, los que cruzan el umbral de alerta fijado en la PC3 (K3 &lt; 77,89; K4 &lt; −4,68 %; K5 &gt; 57,20; K6 &gt; 2,32 %).</p>
    <div class="controles"><label>Mes <select id="f-mes">${meses.map((m) => `<option value="${m}">${mesTxt(m)}</option>`).join('')}</select></label>${botones('resumen')}</div>
    <div class="tabla"><table><thead><tr><th>Región</th><th>K1 Ingresos (S/)</th><th>K2 Clientes facturados</th><th>K3 ARPU (S/)</th><th>K4 Variación mensual</th><th>K5 Reclamos por mil</th><th>K6 Tasa de baja</th></tr></thead><tbody id="t-kpi"></tbody></table></div>
    <h3>K6 tasa de baja mensual por región</h3><canvas id="g-k6"></canvas></div>`;
  $('#f-mes').value = meses[meses.length - 1];
  const pintar = () => {
    const m = $('#f-mes').value; S.filtros = { mes: m };
    const filas = kpi.filter((r) => r.mes === m);
    S.filasActuales = filas;
    $('#t-kpi').innerHTML = filas.map((r) => `<tr><td>${seg(r.segmento_id)}</td><td>${num(r.k1_ingresos)}</td><td>${num(r.k2_clientes, 0)}</td>
      <td class="${r.k3_arpu < UMBRAL.k3 ? 'malo' : ''}">${num(r.k3_arpu)}</td><td class="${r.k4_var_mom < UMBRAL.k4 ? 'malo' : ''}">${pct(r.k4_var_mom)}</td>
      <td class="${r.k5_reclamos_x1000 > UMBRAL.k5 ? 'malo' : ''}">${num(r.k5_reclamos_x1000)}</td><td class="${r.k6_churn_mensual > UMBRAL.k6 ? 'malo' : ''}">${pct(r.k6_churn_mensual)}</td></tr>`).join('');
  };
  $('#f-mes').onchange = pintar; pintar();
  const segs = [...new Set(kpi.map((r) => r.segmento_id))];
  const colores = ['#0b4f6c', '#e07a1f', '#6a4c93', '#2e7d4f', '#b3261e'];
  S.graficos.push(new Chart($('#g-k6'), { type: 'line', data: { labels: meses.map(mesTxt), datasets: segs.map((s, i) => ({ label: seg(s), data: meses.map((m) => { const r = kpi.find((x) => x.mes === m && x.segmento_id === s); return r ? +(r.k6_churn_mensual * 100).toFixed(2) : null; }), borderColor: colores[i % 5], backgroundColor: colores[i % 5], pointRadius: 2, tension: 0.2 })).concat([{ label: 'Umbral 2,32 %', data: meses.map(() => 2.32), borderColor: '#b3261e', borderDash: [4, 4], pointRadius: 0 }]) }, options: { scales: { y: { title: { display: true, text: '%' } } } } }));
  enlazarBotones('resumen', () => S.filasActuales.map((r) => ({ corte: r.corte_id, mes: r.mes, region: r.segmento_id, k1_ingresos: r.k1_ingresos, k2_clientes: r.k2_clientes, k3_arpu: r.k3_arpu, k4_var_mom: r.k4_var_mom, k5_reclamos_x1000: r.k5_reclamos_x1000, k6_churn_mensual: r.k6_churn_mensual })), () => 'kpi_' + S.filtros.mes);
};

VISTAS.ingresos = async () => {
  const [ing, pron] = await Promise.all([rpc('tablero_ingresos'), rpc('tablero_pronostico')]);
  $('#vista').innerHTML = `<div class="tarjeta">
    <h2>Ingresos observados y pronosticados</h2>
    <p class="nota">Observado: ingreso facturado conocido en el corte. M1: tendencia lineal local por sede (ventana de 9 meses). Estimación oficial: la que usa la decisión D3; en Norte a un mes es la persistencia, porque M1 no superó a esa referencia en ese segmento.</p>
    <div class="controles"><label>Región ${opcionesSegmento('f-seg', false)}</label>${botones('ingresos')}</div>
    <div class="leyenda"><span><i style="border-color:var(--obs)"></i>Observado</span><span><i style="border-color:var(--m1);border-top-style:dashed"></i>Estimado por M1</span><span><i style="border-color:var(--ofi);border-top-style:dotted"></i>Estimación oficial</span></div>
    <canvas id="g-ing"></canvas>
    <h3>Pronóstico por sede</h3>
    <div class="tabla"><table><thead><tr><th>Sede</th><th>Horizonte</th><th>Mes</th><th>M1 (S/)</th><th>Persistencia (S/)</th><th>Oficial (S/)</th><th class="t">Fuente oficial</th><th class="t">Modelo</th></tr></thead><tbody id="t-pron"></tbody></table></div>
    <h3>Serie de la región</h3>
    <div class="tabla"><table><thead><tr><th>Mes</th><th class="t">Tipo</th><th>Horizonte</th><th>Ingresos (S/)</th><th class="t">Fuente</th></tr></thead><tbody id="t-ing"></tbody></table></div></div>`;
  let graf;
  const pintar = () => {
    const s = $('#f-seg').value; S.filtros = { region: s };
    const filas = ing.filter((r) => r.segmento_id === s);
    S.filasActuales = filas;
    const meses = [...new Set(filas.map((r) => r.mes))].sort().slice(-15);
    const serie = (t) => meses.map((m) => { const r = filas.find((x) => x.mes === m && x.tipo === t); return r ? +r.ingresos : null; });
    const obs = serie('OBSERVADO'), m1 = serie('ESTIMACION_M1'), of = serie('ESTIMACION_OFICIAL');
    const ult = obs.reduce((a, v, i) => v != null ? i : a, -1);
    if (ult >= 0) { m1[ult] = obs[ult]; of[ult] = obs[ult]; }
    if (graf) graf.destroy();
    graf = new Chart($('#g-ing'), { type: 'line', data: { labels: meses.map(mesTxt), datasets: [
      { label: 'Observado', data: obs, borderColor: '#0b4f6c', backgroundColor: '#0b4f6c', borderWidth: 3, pointRadius: 3 },
      { label: 'Estimado por M1', data: m1, borderColor: '#e07a1f', backgroundColor: '#e07a1f', borderDash: [8, 5], pointStyle: 'triangle', pointRadius: 5 },
      { label: 'Estimación oficial', data: of, borderColor: '#6a4c93', backgroundColor: '#6a4c93', borderDash: [2, 4], pointStyle: 'rectRot', pointRadius: 6 }] },
      options: { plugins: { legend: { display: false }, tooltip: { callbacks: { label: (c) => c.dataset.label + ': S/ ' + num(c.raw) } } }, scales: { y: { title: { display: true, text: 'S/' } } } } });
    S.graficos.push(graf);
    $('#t-pron').innerHTML = pron.filter((r) => r.segmento_id === s).map((r) => `<tr><td>${esc(r.sede_id)}</td><td>${r.horizonte}</td><td>${mesTxt(r.mes)}</td><td>${num(r.ingreso_estimado_m1)}</td><td>${num(r.referencia_persistencia)}</td><td><b>${num(r.estimacion_oficial)}</b></td><td class="t">${esc(r.fuente_oficial)}</td><td class="t">${esc(r.modelo_id)}</td></tr>`).join('');
    $('#t-ing').innerHTML = filas.filter((r) => meses.includes(r.mes)).map((r) => `<tr><td>${mesTxt(r.mes)}</td><td class="t">${r.tipo === 'OBSERVADO' ? 'Observado' : r.tipo === 'ESTIMACION_M1' ? 'Estimado por M1' : 'Estimación oficial'}</td><td>${r.horizonte ?? '—'}</td><td>${num(r.ingresos)}</td><td class="t">${esc(r.fuente ?? '')}</td></tr>`).join('');
  };
  $('#f-seg').onchange = pintar; pintar();
  enlazarBotones('ingresos', () => S.filasActuales, () => 'ingresos_' + S.filtros.region);
};

VISTAS.retencion = async () => {
  const ab = alertasAbiertas().filter((a) => a.tarea === 'M2');
  $('#vista').innerHTML = `<div class="tarjeta">
    <h2>Lista de retención (M2)</h2>
    ${ab.length ? `<div class="aviso"><b>Usar con advertencia.</b> Hay ${ab.length} alerta(s) abiertas sobre M2: ${ab.map((a) => `${esc(a.indicador)} = ${num(a.valor, 4)} (umbral ${num(a.umbral, 4)})`).join('; ')}. Responsable: ${esc(ab[0].responsable)}.</div>` : ''}
    <p class="nota">Probabilidad de baja en el mes de campaña y el siguiente. La marca «contactar» sigue el umbral fijado en validación (15 % de capacidad de contacto).</p>
    <div class="controles"><label>Región ${opcionesSegmento('f-seg', true)}</label><label><input type="checkbox" id="f-solo" checked style="display:inline;width:auto"> Solo marcados para contactar</label>${botones('retencion')}</div>
    <div class="rejilla" id="r-res"></div>
    <h3>Clientes en orden de prioridad</h3>
    <p class="nota" id="r-nota"></p>
    <div class="tabla"><table><thead><tr><th class="t">Región</th><th>Prioridad</th><th class="t">Cliente</th><th>Probabilidad</th><th class="t">Contactar</th><th>Mes de campaña</th></tr></thead><tbody id="t-r"></tbody></table></div></div>`;
  const pintar = async () => {
    const s = $('#f-seg').value || null, solo = $('#f-solo').checked;
    S.filtros = { region: s || 'todas', solo_contactar: solo };
    const filas = await rpc('tablero_riesgo', { p_segmento: s, p_solo_contactar: solo });
    S.filasActuales = filas;
    const porSeg = {}; filas.forEach((r) => { porSeg[r.segmento_id] = (porSeg[r.segmento_id] || 0) + 1; });
    $('#r-res').innerHTML = Object.entries(porSeg).map(([k, v]) => `<div class="kpi"><small>${seg(k)}</small><strong>${num(v, 0)}</strong><small>clientes ${solo ? 'a contactar' : 'puntuados'} · costo S/ ${num(v * 30, 0)}</small></div>`).join('') || '<p class="nota">Sin filas para esta selección.</p>';
    const vis = filas.slice(0, 500);
    $('#r-nota').textContent = filas.length > 500 ? `Se muestran 500 de ${num(filas.length, 0)} filas; la exportación incluye todas.` : `${num(filas.length, 0)} filas.`;
    $('#t-r').innerHTML = vis.map((r) => `<tr><td class="t">${seg(r.segmento_id)}</td><td>${r.prioridad_en_segmento}</td><td class="t">${esc(r.cliente_id)}</td><td>${pct(r.probabilidad, 1)}</td><td class="t">${r.contactar ? 'Sí' : 'No'}</td><td>${mesTxt(r.mes_campania)}</td></tr>`).join('');
  };
  $('#f-seg').onchange = pintar; $('#f-solo').onchange = pintar; await pintar();
  enlazarBotones('retencion', () => S.filasActuales, () => 'retencion_' + S.filtros.region);
};

VISTAS.historia = async () => {
  const kpi = await rpc('tablero_kpi');
  const meses = [...new Set(kpi.map((r) => r.mes))].sort();
  const [p4k, p4p] = await Promise.all([rpc('tablero_pc4_kpi'), rpc('tablero_pc4_puente')]);
  const dd = (r) => r.medida === 'ingresos' ? 2 : 0;
  $('#vista').innerHTML = `<div class="tarjeta">
    <h2>Cubo de ingresos: del total a la factura</h2>
    <p class="nota">Corte ${esc(S.meta.corte.corte_id)}. Haz clic en una región para ver sus sedes y en una sede para ver sus facturas. Cada nivel suma exactamente el anterior.</p>
    <div class="controles"><label>Mes <select id="f-mes">${meses.map((m) => `<option value="${m}">${mesTxt(m)}</option>`).join('')}</select></label>${botones('historia')}</div>
    <div class="miga" id="miga"></div>
    <div class="tabla"><table><thead id="c-h"></thead><tbody id="c-b"></tbody></table></div></div>
    <div class="tarjeta">
    <h2>Corrección histórica (PC4): puente de C1 a C2</h2>
    <p class="nota">A = hechos y catálogo de C1; B = hechos de C2 con catálogo de C1; C = hechos y catálogo de C2. Efecto de hechos = B − A; reclasificación = C − B. La reclasificación de Trujillo a Centro suma cero en el total.</p>
    <div class="tabla"><table><thead><tr><th class="t">Medida</th><th>Mes</th><th class="t">Región</th><th>A</th><th>B</th><th>C</th><th>Hechos B − A</th><th>Reclasificación C − B</th><th>Total C − A</th></tr></thead><tbody>${p4p.map((r) => `<tr><td class="t">${r.medida}</td><td>${mesTxt(r.mes)}</td><td class="t">${seg(r.segmento_id)}</td><td>${num(r.a, dd(r))}</td><td>${num(r.b, dd(r))}</td><td>${num(r.c, dd(r))}</td><td>${num(r.efecto_hechos, dd(r))}</td><td>${num(r.efecto_reclasificacion, dd(r))}</td><td>${num(r.variacion_total, dd(r))}</td></tr>`).join('')}</tbody></table></div>
    <h3>Lectura por corte fijado (P4-C0, P4-C1, P4-C2)</h3>
    <div class="controles"><label>Corte <select id="p-corte"><option value="0">P4-C0</option><option value="1">P4-C1</option><option value="2" selected>P4-C2</option></select></label>
      <label>Mes <select id="p-mes"><option value="2026-08-01">ago-2026</option><option value="2026-09-01" selected>sep-2026</option><option value="2026-10-01">oct-2026</option></select></label>
      <label>Región ${opcionesSegmento('p-seg', false)}</label>
      <button class="secundario" id="p-csv">Exportar facturas del corte</button></div>
    <div class="tabla"><table><thead><tr><th>Corte</th><th>Mes</th><th class="t">Región</th><th>Ingresos</th><th>Reclamos</th><th>Clientes</th></tr></thead><tbody id="p-k"></tbody></table></div></div>`;
  $('#f-mes').value = meses[meses.length - 1];
  let nivel = { tipo: 'mes' };
  const pintarCubo = async () => {
    const m = $('#f-mes').value;
    if (nivel.tipo === 'factura') {
      const filas = await rpc('tablero_detalle', { p_mes: m, p_segmento: nivel.seg, p_sede: nivel.sede });
      S.filtros = { mes: m, region: nivel.seg, sede: nivel.sede, nivel: 'factura' }; S.filasActuales = filas;
      $('#miga').innerHTML = `<a data-n="mes">Total</a> › <a data-n="seg">${seg(nivel.seg)}</a> › ${esc(nivel.sede)} (${num(filas.length, 0)} facturas, S/ ${num(filas.reduce((a, r) => a + +r.monto, 0))})`;
      $('#c-h').innerHTML = '<tr><th class="t">Factura</th><th>Versión</th><th class="t">Cliente</th><th class="t">Sede</th><th>Monto (S/)</th></tr>';
      $('#c-b').innerHTML = filas.slice(0, 1000).map((r) => `<tr><td class="t">${esc(r.factura_id)}</td><td>${r.version}</td><td class="t">${esc(r.cliente_id)}</td><td class="t">${esc(r.sede_id)}</td><td>${num(r.monto)}</td></tr>`).join('');
    } else {
      const cubo = await rpc('tablero_cubo', { p_mes: m });
      let filas;
      if (nivel.tipo === 'mes') { filas = cubo.filter((r) => r.nivel !== 'mes-segmento-sede'); $('#miga').innerHTML = 'Total › regiones'; }
      else { filas = cubo.filter((r) => r.nivel === 'mes-segmento-sede' && r.segmento_id === nivel.seg); $('#miga').innerHTML = `<a data-n="mes">Total</a> › ${seg(nivel.seg)} › sedes`; }
      S.filtros = { mes: m, nivel: nivel.tipo, region: nivel.seg || 'todas' }; S.filasActuales = filas;
      $('#c-h').innerHTML = '<tr><th class="t">Nivel</th><th class="t">Región</th><th class="t">Sede</th><th>Facturas</th><th>Ingresos (S/)</th></tr>';
      $('#c-b').innerHTML = filas.map((r) => `<tr><td class="t">${r.nivel}</td><td class="t">${r.segmento_id === 'TODOS' ? 'Todas' : `<a class="lnk" data-seg="${r.segmento_id}">${seg(r.segmento_id)}</a>`}</td><td class="t">${r.sede_id === 'TODAS' ? '—' : `<a class="lnk" data-sede="${r.sede_id}" data-seg2="${r.segmento_id}">${esc(r.sede_id)}</a>`}</td><td>${num(r.facturas, 0)}</td><td>${num(r.ingresos)}</td></tr>`).join('');
    }
    $('#vista').querySelectorAll('a[data-seg]').forEach((a) => a.onclick = () => { nivel = { tipo: 'seg', seg: a.dataset.seg }; pintarCubo(); });
    $('#vista').querySelectorAll('a[data-sede]').forEach((a) => a.onclick = () => { nivel = { tipo: 'factura', seg: a.dataset.seg2, sede: a.dataset.sede }; pintarCubo(); });
    $('#miga').querySelectorAll('a[data-n]').forEach((a) => a.onclick = () => { nivel = a.dataset.n === 'mes' ? { tipo: 'mes' } : { tipo: 'seg', seg: nivel.seg }; pintarCubo(); });
  };
  $('#f-mes').onchange = () => { nivel = { tipo: 'mes' }; pintarCubo(); };
  await pintarCubo();
  const pintarP4 = () => {
    const c = +$('#p-corte').value;
    $('#p-k').innerHTML = p4k.filter((r) => r.corte_n === c).map((r) => `<tr><td>P4-C${r.corte_n}</td><td>${mesTxt(r.mes)}</td><td class="t">${seg(r.segmento_id)}</td><td>${num(r.ingresos)}</td><td>${r.reclamos}</td><td>${num(r.clientes, 0)}</td></tr>`).join('');
  };
  $('#p-corte').onchange = pintarP4; pintarP4();
  $('#p-csv').onclick = async () => {
    const c = +$('#p-corte').value, m = $('#p-mes').value, s = $('#p-seg').value;
    const filas = await rpc('tablero_pc4_detalle', { p_corte: c, p_mes: m, p_segmento: s });
    S.filtros = { pc4_corte: 'P4-C' + c, mes: m, region: s };
    exportar('historia_pc4', filas, `pc4_facturas_P4-C${c}_${m.slice(0, 7)}_${s}`);
  };
  enlazarBotones('historia', () => S.filasActuales, () => 'cubo_' + S.filtros.mes + '_' + S.filtros.nivel);
};

VISTAS.operacion = async () => {
  const m = S.meta;
  const filasPub = (m.publicaciones || []);
  $('#vista').innerHTML = `<div class="tarjeta"><h2>Publicaciones vigentes</h2>
    <div class="tabla"><table><thead><tr><th class="t">Tarea</th><th>Publicación</th><th class="t">Modelo</th><th class="t">Estado</th><th>Instante</th><th>Corte</th><th class="t">Horizonte</th><th>Filas</th><th>Generado</th><th>Antigüedad (días)</th><th>Alertas abiertas</th></tr></thead>
    <tbody>${filasPub.map((p) => `<tr><td class="t">${p.tarea}</td><td>${p.pub_n}</td><td class="t">${esc(p.modelo_id)}</td><td class="t">${esc(p.estado_modelo)}</td><td>${esc(String(p.instante_prediccion).replace('T', ' ').slice(0, 16))}</td><td>${esc(p.corte_id)}</td><td class="t">${esc(p.horizonte)}</td><td>${num(p.filas_publicadas, 0)}</td><td>${fecha(p.generado)}</td><td>${p.antiguedad_dias}</td><td>${p.alertas_abiertas}</td></tr>`).join('')}</tbody></table></div></div>
    <div class="tarjeta"><h2>Alertas de monitoreo</h2>
    <div class="tabla"><table><thead><tr><th>N.º</th><th class="t">Tarea</th><th class="t">Indicador</th><th>Valor</th><th>Umbral</th><th class="t">Estado</th><th class="t">Acción</th><th class="t">Responsable</th><th>Abierta</th></tr></thead>
    <tbody>${(m.alertas || []).map((a) => `<tr><td>${a.alerta_id}</td><td class="t">${a.tarea}</td><td class="t">${esc(a.indicador)}</td><td>${num(a.valor, 4)}</td><td>${num(a.umbral, 4)}</td><td class="t ${a.estado === 'ABIERTA' ? 'malo' : ''}">${a.estado}</td><td class="t">${esc(a.accion)}</td><td class="t">${esc(a.responsable)}</td><td>${fecha(a.creada_en)}</td></tr>`).join('')}</tbody></table></div></div>
    <div class="tarjeta"><h2>Umbrales de monitoreo</h2>
    <div class="tabla"><table><thead><tr><th class="t">Tarea</th><th class="t">Indicador</th><th class="t">Operador</th><th>Valor</th><th class="t">Acción</th><th class="t">Responsable</th></tr></thead>
    <tbody>${(m.umbrales || []).map((u) => `<tr><td class="t">${u.tarea}</td><td class="t">${esc(u.indicador)}</td><td class="t">${esc(u.operador)}</td><td>${num(u.valor, 4)}</td><td class="t">${esc(u.accion)}</td><td class="t">${esc(u.responsable)}</td></tr>`).join('')}</tbody></table></div></div>
    <div class="tarjeta"><h2>Corridas recientes y sus etapas</h2>
    <div class="tabla"><table><thead><tr><th class="t">run_id</th><th class="t">Flujo</th><th class="t">Entorno</th><th class="t">Servicio e identidad</th><th class="t">Estado</th><th>Inicio</th><th class="t">Etapas</th></tr></thead>
    <tbody>${(m.corridas || []).map((r) => `<tr><td class="t">${esc(r.run_id)}</td><td class="t">${esc(r.flujo)}</td><td class="t">${esc(r.entorno)}</td><td class="t">${esc(r.servicio)} · ${esc(r.identidad)}</td><td class="t">${esc(r.estado)}</td><td>${fecha(r.iniciado)}</td><td class="t">${(r.etapas || []).map((e) => `${esc(e.etapa)}: ${esc(e.estado)}`).join(' › ')}</td></tr>`).join('')}</tbody></table></div></div>`;
};

iniciar();
