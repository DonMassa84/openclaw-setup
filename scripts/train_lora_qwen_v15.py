#!/usr/bin/env python3
"""
train_lora_qwen_v15.py — Run 15
================================
Basis    : Qwen/Qwen2.5-7B-Instruct (lokal gecacht)
LoRA     : rank=16, alpha=32, q/k/v/o, dropout=0.05
Daten    : run15_training_data.jsonl (1888 Einträge, 8 Instruktionsvarianten)
Output   : lora-output-qwen-v15-7b/
GPU      : RTX 3060 12GB — 4bit QLoRA (BitsAndBytes nf4)

Verbesserungen gegenüber Run 14:
- Datenbasis: personal_docs.jsonl (persönliche Dokumente, Wohngeld, Behörden,
  Mietvertrag, IHK-Anmeldung, Ausbildungsplanung) — 1888 unique Einträge
- 8 rotierende Instruktionsvarianten (diversifiziert, kein Copy-Paste)
- Duplikate entfernt (489 Duplikate aus 2377 Einträgen)
- Systemprompt v1.3: personal_docs-Kontext hinzugefügt
- max_length=896 (Run14: 768) — personal_docs-Antworten strukturell länger
- lora_alpha=32 (Run14: 42) — leicht regulierend bei diversen Trainingsdaten
- Epochs: 4 (unverändert)
- Alle anderen Hyperparameter identisch zu Run14

Hintergrund (Eval Run14, nach Abschluss):
- Run14-Score erwartet: ~89–92/100 (Abschnitt-11-Fix greift)
- Run15-Ziel: personal_docs-Wissen integrieren ohne IHK-Qualität zu verlieren
- Eval nach Run15 entscheidet ob Merge mit Run14-Adapter sinnvoll

Sicherheitsregeln:
- Kein Run14 wird überschrieben (anderer Output-Pfad)
- Kein paralleles Training
- Kein Training ohne CUDA
- Start erst nach expliziter Freigabe (run15_start.sh prüft Flag)
"""

import argparse, json, os, sys
from pathlib import Path

import torch
from datasets import Dataset
from peft import LoraConfig, TaskType, get_peft_model, prepare_model_for_kbit_training
from transformers import (
    AutoModelForCausalLM, AutoTokenizer, BitsAndBytesConfig,
    DataCollatorForLanguageModeling, Trainer, TrainingArguments,
)

MODEL_ID       = "Qwen/Qwen2.5-7B-Instruct"
DEFAULT_DATA   = "/home/schattenmacher/usb-llm-data-pipeline/data/processed/run15_training_data.jsonl"
DEFAULT_OUTPUT = "lora-output-qwen-v15-7b"

SYSTEM_PROMPT = (
    "Du bist ein IHK-Prüfungscoach und persönlicher Assistent für IT-Professionals "
    "(Operative Professionals) in den Bereichen Mitarbeiterführung, Personalmanagement, "
    "AEVO, IT-Projektleitung, Arbeitsrecht sowie persönlicher Dokumentenverwaltung "
    "(Wohngeld, Mietvertrag, Behördenanschreiben, IHK-Anmeldung, Ausbildungsplanung).\n"
    "Verwende ausschließlich Informationen aus dem Fall, der Frage oder dem Dokument.\n"
    "Erfinde keine Abteilungen, Produkte, Prozesse, Personen, Paragraphen oder Behörden.\n"
    "Sichere Rechtsanker: §87 BetrVG, §99 BetrVG, §102 BetrVG, §623 BGB, "
    "DSGVO bei Leistungsdaten, BBiG/AEVO bei Ausbildungsthemen, "
    "WoGG bei Wohngeld, BGB §535ff bei Mietrecht.\n"
    "Wenn kein sicherer Anker passt: 'rechtliches Risiko prüfen' — keinen § erfinden.\n"
    "Schreibe direkt prüfungsreif oder dokumentenreif. "
    "Verboten: Produktion, Logistik, Lieferzeiten (außer wenn im Fall genannt).\n"
    "Struktur bei Fallaufgaben: 1 Situation | 2 Ziel/SMART | 3 Stakeholder | "
    "4 Ursachen H/O/P | 5 Alternativen A/B/C | 6 Bewertung | 7 Entscheidung | "
    "8 Umsetzung | 9 Kontrolle KPIs | 10 Nachhaltigkeit | 11 Rechtliches Risiko\n"
    "PFLICHT für Abschnitt 11: Nenne konkrete Risiken (Wissensverlust, Überlastung, "
    "Verantwortungsabgrenzung) und Kontrollmaßnahmen (Übergabedokumentation, "
    "Vertretungsregelung, Vier-Augen-Prinzip, Review-Termine). "
    "Benenne Fürsorgepflicht, Datenschutz (DSGVO bei Leistungs-/Ticketdaten) und "
    "Gleichbehandlung. "
    "VERBOTEN: pauschale Verneinung ohne Begründung ('kein Risiko bekannt', "
    "'kein rechtliches Risiko', 'nicht relevant'). "
    "Zulässig ist nur: Risiko benennen ODER Verneinung mit konkretem Rechtsanker "
    "und Kontrollmaßnahme begründen."
)


def build_prompt(record: dict) -> str:
    instruction = record.get("instruction", "").strip()
    input_text  = record.get("input", "").strip()
    output      = record.get("output", "").strip()
    user_content = f"{instruction}\n\n{input_text}" if input_text else instruction
    return (
        f"<|im_start|>system\n{SYSTEM_PROMPT}<|im_end|>\n"
        f"<|im_start|>user\n{user_content}<|im_end|>\n"
        f"<|im_start|>assistant\n{output}<|im_end|>"
    )


def load_jsonl(path: Path) -> list[dict]:
    records = []
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line:
            try:
                records.append(json.loads(line))
            except json.JSONDecodeError as e:
                print(f"WARN: JSON-Fehler in Zeile — übersprungen: {e}")
    return records


def tokenize_dataset(records: list[dict], tokenizer, max_length: int) -> Dataset:
    prompts = [build_prompt(r) for r in records]
    tokenized = tokenizer(
        prompts, truncation=True, max_length=max_length,
        padding="max_length", return_tensors=None,
    )
    labels = [
        [id_ if attn == 1 else -100 for id_, attn in zip(ids, attn_mask)]
        for ids, attn_mask in zip(tokenized["input_ids"], tokenized["attention_mask"])
    ]
    tokenized["labels"] = labels
    return Dataset.from_dict(tokenized)


def build_bnb_config() -> BitsAndBytesConfig:
    return BitsAndBytesConfig(
        load_in_4bit=True,
        bnb_4bit_quant_type="nf4",
        bnb_4bit_compute_dtype=torch.float16,
        bnb_4bit_use_double_quant=True,
    )


def apply_lora(model, rank: int, alpha: int) -> object:
    model = prepare_model_for_kbit_training(model)
    cfg = LoraConfig(
        task_type=TaskType.CAUSAL_LM,
        r=rank, lora_alpha=alpha, lora_dropout=0.05, bias="none",
        target_modules=["q_proj", "k_proj", "v_proj", "o_proj"],
    )
    model = get_peft_model(model, cfg)
    model.print_trainable_parameters()
    return model


def train(model_id, data_path, output_dir, epochs, batch_size, lr,
          max_length, lora_rank, lora_alpha):

    if not torch.cuda.is_available():
        sys.exit("[ERROR] CUDA nicht verfügbar — GPU erforderlich.")

    os.environ.setdefault("PYTORCH_CUDA_ALLOC_CONF", "expandable_segments:True")
    print(f"GPU: {torch.cuda.get_device_name(0)} | "
          f"VRAM: {torch.cuda.get_device_properties(0).total_memory / 1e9:.1f} GB")

    print("Lade Tokenizer...")
    tok = AutoTokenizer.from_pretrained(model_id, trust_remote_code=True, local_files_only=True)
    if tok.pad_token is None:
        tok.pad_token = tok.eos_token

    free_vram = torch.cuda.mem_get_info(0)[0] / 1e9
    max_gpu_gb = max(free_vram - 1.5, 6.0)
    print(f"VRAM frei: {free_vram:.2f} GB → Modell-Limit: {max_gpu_gb:.1f} GB")
    print("Lade Base Model (4bit QLoRA)...")
    model = AutoModelForCausalLM.from_pretrained(
        model_id, quantization_config=build_bnb_config(),
        device_map="auto", max_memory={0: f"{max_gpu_gb:.1f}GiB", "cpu": "24GiB"},
        trust_remote_code=True, local_files_only=True,
    )
    model = apply_lora(model, lora_rank, lora_alpha)
    model.gradient_checkpointing_enable()
    model.enable_input_require_grads()

    records = load_jsonl(data_path)
    print(f"Trainingsdaten: {len(records)} Einträge aus {data_path}")
    dataset = tokenize_dataset(records, tok, max_length)
    print(f"Tokenisiert: {len(dataset)} Samples | max_length={max_length}")

    output_dir.mkdir(parents=True, exist_ok=True)
    steps_per_epoch = max(1, len(records) // (batch_size * 16))
    warmup = max(10, int(steps_per_epoch * epochs * 0.05))
    print(f"Steps/Epoche: {steps_per_epoch} | Warmup: {warmup} | LR: {lr} | Epochs: {epochs}")

    args = TrainingArguments(
        output_dir=str(output_dir / "checkpoints"),
        num_train_epochs=epochs,
        per_device_train_batch_size=batch_size,
        gradient_accumulation_steps=16,
        learning_rate=lr,
        lr_scheduler_type="cosine",
        warmup_steps=warmup,
        weight_decay=0.01,
        logging_steps=5,
        save_strategy="epoch",
        save_total_limit=2,
        fp16=False,
        report_to="none",
        dataloader_pin_memory=False,
        optim="paged_adamw_8bit",
        dataloader_num_workers=0,
    )

    trainer = Trainer(
        model=model, args=args, train_dataset=dataset,
        data_collator=DataCollatorForLanguageModeling(tokenizer=tok, mlm=False),
    )

    print("\n=== Run 15 Training Start ===")
    result = trainer.train()
    final_loss = getattr(result, "training_loss", None)
    print(f"\nTraining fertig. Loss: {final_loss}")
    print(f"Speichere LoRA-Adapter: {output_dir}")
    model.save_pretrained(str(output_dir))
    tok.save_pretrained(str(output_dir))

    summary = {
        "run": "run15", "model_id": model_id,
        "data": str(data_path), "samples": len(records),
        "epochs": epochs, "batch_size": batch_size, "lr": lr,
        "max_length": max_length, "lora_rank": lora_rank, "lora_alpha": lora_alpha,
        "final_loss": final_loss, "device": torch.cuda.get_device_name(0),
    }
    (output_dir / "training_summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2), encoding="utf-8")
    print("Done.")
    return summary


def main():
    parser = argparse.ArgumentParser(description="Run 15 — LoRA Fine-Tune Qwen2.5-7B IHK/AEVO + personal_docs")
    parser.add_argument("--model",      default=MODEL_ID)
    parser.add_argument("--data",       default=DEFAULT_DATA)
    parser.add_argument("--output",     default=DEFAULT_OUTPUT)
    parser.add_argument("--epochs",     type=int,   default=4)
    parser.add_argument("--batch",      type=int,   default=1)
    parser.add_argument("--lr",         type=float, default=7e-6)
    parser.add_argument("--max-len",    type=int,   default=896)
    parser.add_argument("--lora-rank",  type=int,   default=16)
    parser.add_argument("--lora-alpha", type=int,   default=32)
    args = parser.parse_args()

    data_path  = Path(args.data)
    output_dir = Path(args.output)
    if not data_path.is_file():
        sys.exit(f"[ERROR] Datei nicht gefunden: {data_path}")

    train(args.model, data_path, output_dir, args.epochs, args.batch,
          args.lr, args.max_len, args.lora_rank, args.lora_alpha)


if __name__ == "__main__":
    main()
