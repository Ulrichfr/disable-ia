const files = [];
const form = document.querySelector("#form");
const input = document.querySelector("#files");
const drop = document.querySelector("#drop");
const fileList = document.querySelector("#file-list");
const start = document.querySelector("#start");
const cancel = document.querySelector("#cancel");
const jobNode = document.querySelector("#job");
const engineLine = document.querySelector("#engine-line");
const updateButton = document.querySelector("#update");
const modeHelp = document.querySelector("#mode-help");
const backendField = document.querySelector("#backend-field");
const stripField = document.querySelector("#strip-field");
const keepField = document.querySelector("#keep-field");

const help = {
  clean: "Retire une marque visible connue, puis toutes les métadonnées d'IA, et relit le fichier.",
  visible: "Retire les marques visibles connues. Les métadonnées d'IA partent avec, si l'option est cochée.",
  metadata: "Retire C2PA, EXIF, XMP, IPTC et les étiquettes AIGC, sans toucher aux pixels.",
  identify: "Repère les marques et la provenance, sans modifier les fichiers.",
  synthid: "Régénère les pixels avec le profil Google sur le GPU NVIDIA, puis retire les métadonnées. Le premier fichier télécharge les modèles."
};

const actions = {
  clean: "Nettoyer",
  visible: "Retirer les marques",
  metadata: "Retirer les métadonnées",
  identify: "Identifier",
  synthid: "Retirer SynthID"
};

let currentJob = null;
let pollTimer = 0;

input.addEventListener("change", () => addFiles(input.files));
drop.addEventListener("dragover", (event) => {
  event.preventDefault();
  drop.classList.add("over");
});
drop.addEventListener("dragleave", () => drop.classList.remove("over"));
drop.addEventListener("drop", (event) => {
  event.preventDefault();
  drop.classList.remove("over");
  addFiles(event.dataTransfer.files);
});

document.querySelectorAll('input[name="mode"]').forEach((node) => {
  node.addEventListener("change", syncMode);
});
form.addEventListener("submit", submitJob);
cancel.addEventListener("click", cancelJob);
updateButton.addEventListener("click", requestUpdate);
syncMode();
refreshEngine();

function addFiles(list) {
  for (const file of list) files.push(file);
  input.value = "";
  renderFiles();
}

function renderFiles() {
  fileList.replaceChildren();
  files.forEach((file, index) => {
    const item = document.createElement("li");
    const name = document.createElement("span");
    name.textContent = file.name;
    const remove = document.createElement("button");
    remove.type = "button";
    remove.textContent = "Retirer";
    remove.addEventListener("click", () => {
      files.splice(index, 1);
      renderFiles();
    });
    item.append(name, remove);
    fileList.append(item);
  });
}

function selectedMode() {
  return document.querySelector('input[name="mode"]:checked').value;
}

function syncMode() {
  const mode = selectedMode();
  modeHelp.textContent = help[mode];
  start.textContent = actions[mode];
  backendField.hidden = mode !== "visible" && mode !== "clean";
  stripField.hidden = mode !== "visible";
  keepField.hidden = mode !== "metadata";
}

async function submitJob(event) {
  event.preventDefault();
  if (!files.length) return;
  const body = new FormData();
  for (const file of files) body.append("file", file, file.name);
  body.set("mode", selectedMode());
  body.set("backend", document.querySelector("#backend").value);
  body.set("strip_metadata", document.querySelector("#strip").checked ? "1" : "0");
  body.set("keep_standard", document.querySelector("#keep").checked ? "1" : "0");
  start.disabled = true;
  const response = await fetch("/api/jobs", { method: "POST", body });
  const payload = await response.json();
  start.disabled = false;
  if (!response.ok) {
    showError(payload.error || "Le lot n'a pas pu démarrer.");
    return;
  }
  currentJob = payload.id;
  cancel.hidden = false;
  renderJob(payload);
  poll();
}

function poll() {
  window.clearTimeout(pollTimer);
  pollTimer = window.setTimeout(async () => {
    if (!currentJob) return;
    const response = await fetch(`/api/jobs/${currentJob}`);
    if (!response.ok) return;
    const payload = await response.json();
    renderJob(payload);
    if (payload.status === "queued" || payload.status === "running") poll();
    else cancel.hidden = true;
  }, 700);
}

async function cancelJob() {
  if (!currentJob) return;
  await fetch(`/api/jobs/${currentJob}/cancel`, { method: "POST" });
  poll();
}

function renderJob(job) {
  jobNode.hidden = false;
  const title = document.createElement("h2");
  title.textContent = `${job.processed} / ${job.total}`;
  const nodes = [title];
  if (job.items.some((item) => item.has_output)) {
    const link = document.createElement("a");
    link.href = `/api/jobs/${job.id}/archive`;
    link.setAttribute("download", "");
    link.textContent = "Télécharger le lot";
    const line = document.createElement("p");
    line.className = "links";
    line.append(link);
    nodes.push(line);
  }
  for (const item of job.items) nodes.push(card(job.id, item));
  jobNode.replaceChildren(...nodes);
}

function card(jobId, item) {
  const root = document.createElement("article");
  root.className = "card";
  const preview = document.createElement("div");
  preview.className = "preview";
  preview.append(picture(`/api/jobs/${jobId}/items/${item.id}/source`, "Source"));
  if (item.has_output) preview.append(picture(`/api/jobs/${jobId}/items/${item.id}/output`, "Résultat"));
  else preview.append(emptyFrame(item.report ? "Rapport" : "Résultat"));
  const text = document.createElement("div");
  const name = document.createElement("strong");
  name.textContent = item.name;
  const state = document.createElement("div");
  state.className = `state ${item.state}`;
  state.textContent = label(item.state);
  text.append(name, state);
  if (item.detail) {
    const detail = document.createElement("p");
    detail.className = "meta";
    detail.textContent = item.detail;
    text.append(detail);
  }
  if (item.report) text.append(reportBlock(item.report));
  if (item.has_output) {
    const link = document.createElement("a");
    link.href = `/api/jobs/${jobId}/items/${item.id}/output?download=1`;
    link.setAttribute("download", item.name);
    link.textContent = "Télécharger";
    const line = document.createElement("p");
    line.className = "links";
    line.append(link);
    text.append(line);
  }
  root.append(preview, text);
  return root;
}

function picture(url, caption) {
  const image = document.createElement("img");
  image.src = url;
  image.alt = caption;
  return image;
}

function emptyFrame(caption) {
  const node = document.createElement("div");
  node.className = "empty";
  node.textContent = caption;
  return node;
}

function reportBlock(report) {
  const node = document.createElement("div");
  node.className = "meta";
  const lines = [
    report.verdict,
    `Plateforme : ${report.platform}`,
    `Confiance : ${report.confidence}`
  ];
  if (report.watermarks && report.watermarks.length) lines.push(report.watermarks.join(", "));
  if (report.clashes && report.clashes.length) lines.push(report.clashes.join(", "));
  node.textContent = lines.filter(Boolean).join(" · ");
  return node;
}

function label(state) {
  return {
    queued: "En attente",
    running: "En cours",
    cleaned: "Traité",
    residual: "Signal restant",
    no_mark: "Pas de marque visible",
    identified: "Identifié",
    failed: "Échec",
    cancelled: "Annulé"
  }[state] || state;
}

function showError(message) {
  jobNode.hidden = false;
  jobNode.textContent = message;
}

async function refreshEngine() {
  const response = await fetch("/api/engine");
  if (!response.ok) return;
  const info = await response.json();
  const parts = [];
  if (info.version) parts.push(`v${info.version}`);
  if (info.commit) parts.push(info.commit);
  if (info.gpu) parts.push(info.gpu);
  else if (info.synthid && !info.cuda) parts.push("CUDA absent");
  engineLine.textContent = info.update_message || parts.join(" · ") || "Moteur installé";
  const synthidChoice = document.querySelector("#synthid-choice");
  const cudaReady = Boolean(info.cuda && info.synthid);
  synthidChoice.hidden = !cudaReady;
  if (!cudaReady && selectedMode() === "synthid") {
    document.querySelector('input[name="mode"][value="clean"]').checked = true;
    syncMode();
  }
  updateButton.disabled = Boolean(info.updating);
  if (info.updating) window.setTimeout(refreshEngine, 1000);
}

async function requestUpdate() {
  updateButton.disabled = true;
  const response = await fetch("/api/engine/update", { method: "POST" });
  const payload = await response.json();
  if (!response.ok) {
    engineLine.textContent = payload.error || "La mise à jour a échoué.";
    updateButton.disabled = false;
    return;
  }
  refreshEngine();
}
