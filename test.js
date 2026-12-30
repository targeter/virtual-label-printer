"use strict";

const connection = document.querySelector("#connection");
const print = document.querySelector("#print");
const port = document.querySelector("#port");
const address = document.querySelector("#address");
const printer = document.querySelector("#printer");
const discover = document.querySelector("#discover");
const send = document.querySelector("#send");
const status = document.querySelector("#status");
const help = document.querySelector("#help");
const testLabel = "^XA^FO36,36^A0N,36,36^FDVirtual Label Printer^FS^FO36,92^A0N,26,26^FDBrowser Print test^FS^XZ";

const linkedPort = new URLSearchParams(location.hash.slice(1)).get("port");
if (linkedPort && /^\d{1,5}$/.test(linkedPort) && Number(linkedPort) >= 1 && Number(linkedPort) <= 65535) {
  port.value = String(Number(linkedPort));
}

function origin() {
  return `https://localhost:${port.valueAsNumber}`;
}

function resetDiscovery() {
  print.hidden = true;
  printer.replaceChildren();
  status.textContent = "";
  address.textContent = port.validity.valid ? origin() : "";
}

async function request(path, options = {}) {
  const response = await fetch(origin() + path, {
    credentials: "omit",
    redirect: "error",
    cache: "no-store",
    signal: AbortSignal.timeout(6000),
    ...options,
  });
  if (!response.ok) throw new Error(`The emulator returned HTTP ${response.status} for ${path.split("?")[0]}.`);
  return response;
}

function reportFailure(error) {
  status.textContent = ["TypeError", "TimeoutError", "AbortError"].includes(error.name)
    ? `Could not reach ${origin()} from this browser. Check the connection steps below and try again.`
    : error.message;
  help.open = true;
}

function setBusy(busy) {
  port.disabled = busy;
  discover.disabled = busy;
  send.disabled = busy;
  printer.disabled = busy;
}

port.addEventListener("input", resetDiscovery);
resetDiscovery();

connection.addEventListener("submit", async (event) => {
  event.preventDefault();
  resetDiscovery();
  if (!port.validity.valid) return;
  setBusy(true);
  status.textContent = "Looking for printers…";
  try {
    const [available, defaultPrinter] = await Promise.all([
      request("/available").then((response) => response.json()),
      request("/default").then((response) => response.json()),
    ]);
    if (!Array.isArray(available.printer) || !available.printer.length) {
      throw new Error("The emulator did not return any printers.");
    }
    const placeholder = new Option("Choose a printer", "", true, true);
    placeholder.disabled = true;
    printer.add(placeholder);
    for (const device of available.printer) {
      const suffix = device.uid === defaultPrinter.uid ? " (Default)" : "";
      printer.add(new Option(device.name + suffix, device.uid));
    }
    print.hidden = false;
    status.textContent = `Found ${available.printer.length} printer${available.printer.length === 1 ? "" : "s"}.`;
  } catch (error) {
    reportFailure(error);
  } finally {
    setBusy(false);
  }
});

print.addEventListener("submit", async (event) => {
  event.preventDefault();
  if (print.hidden || !printer.value || !port.validity.valid) return;
  const name = printer.selectedOptions[0].textContent;
  setBusy(true);
  status.textContent = "Sending test label…";
  try {
    await request("/write?" + new URLSearchParams({ uid: printer.value }), {
      method: "POST",
      headers: { "Content-Type": "text/plain" },
      body: testLabel,
    });
    status.textContent = `Test label sent to ${name}. Check the preview in Virtual Label Printer.`;
  } catch (error) {
    reportFailure(error);
  } finally {
    setBusy(false);
  }
});
