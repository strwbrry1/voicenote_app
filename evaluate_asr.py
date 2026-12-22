import argparse
import csv
import gc
import json
import re
import time

from math import gcd
from pathlib import Path

import jiwer
import numpy as np
import sherpa_onnx
import soundfile as sf

from scipy.signal import resample_poly


# ============================================================
# ПУТИ
# ============================================================

ROOT = Path(__file__).resolve().parent

ASR_TEST_DIR = ROOT / "asr_test"

FARFIELD_DIR = ASR_TEST_DIR / "audio" / "farfield"

MANIFEST_FILE = FARFIELD_DIR / "manifest.jsonl"

SMALL_MODEL_DIR = ROOT / "assets" / "models" / "ru_small"

PREDICTIONS_FILE = ASR_TEST_DIR / "farfield_predictions.csv"

METRICS_FILE = ASR_TEST_DIR / "farfield_metrics.csv"

SAMPLE_RATE = 16000


# ============================================================
# ПОИСК ФАЙЛОВ МОДЕЛИ
# ============================================================

def get_model_files(directory):
    """
    Находит файлы модели.

    Для обеих моделей используем:
    encoder.int8.onnx
    decoder.onnx
    joiner.int8.onnx
    tokens.txt

    При отсутствии INT8-файла энкодера или joiner
    используется обычная версия.
    """

    directory = Path(directory)

    if not directory.is_dir():
        return None

    encoder = next(
        (
            directory / name
            for name in [
                "encoder.int8.onnx",
                "encoder.onnx",
            ]
            if (directory / name).is_file()
        ),
        None,
    )

    decoder = next(
        (
            directory / name
            for name in [
                "decoder.onnx",
                "decoder.int8.onnx",
            ]
            if (directory / name).is_file()
        ),
        None,
    )

    joiner = next(
        (
            directory / name
            for name in [
                "joiner.int8.onnx",
                "joiner.onnx",
            ]
            if (directory / name).is_file()
        ),
        None,
    )

    tokens = directory / "tokens.txt"

    if all([encoder, decoder, joiner, tokens.is_file()]):
        return {
            "encoder": encoder,
            "decoder": decoder,
            "joiner": joiner,
            "tokens": tokens,
        }

    return None


def find_large_model():
    """
    Ищет большую модель внутри asr_test.
    Поддерживает как файлы непосредственно в asr_test,
    так и отдельную папку модели.
    """

    if not ASR_TEST_DIR.exists():
        raise FileNotFoundError(
            f"Каталог не найден: {ASR_TEST_DIR}"
        )

    candidates = []

    for tokens_file in ASR_TEST_DIR.rglob("tokens.txt"):
        directory = tokens_file.parent

        # Не ищем модели внутри папки с аудиоданными.
        try:
            directory.relative_to(ASR_TEST_DIR / "audio")
            continue
        except ValueError:
            pass

        if get_model_files(directory):
            candidates.append(directory)

    # Убираем возможные дубликаты.
    candidates = list(dict.fromkeys(candidates))

    if not candidates:
        raise FileNotFoundError(
            "Не удалось найти большую модель в asr_test. "
            "Проверь наличие encoder, decoder, joiner и tokens.txt."
        )

    if len(candidates) == 1:
        return candidates[0]

    # Если моделей несколько, выбираем каталог Zipformer RU.
    zipformer_candidates = [
        path
        for path in candidates
        if "zipformer-ru" in path.name.lower()
    ]

    if len(zipformer_candidates) == 1:
        return zipformer_candidates[0]

    raise RuntimeError(
        "Найдено несколько каталогов моделей:\n"
        + "\n".join(str(path) for path in candidates)
        + "\nУкажи нужный каталог вручную в find_large_model()."
    )


# ============================================================
# ЧТЕНИЕ DATASET GOLOS
# ============================================================

def resolve_audio_path(audio_filepath):
    """
    Разрешает путь из manifest.jsonl.

    Например:
    files/58b586f67f5e634506e215df5996b82e.wav

    превращается в:
    asr_test/audio/farfield/files/58b586f67f5e634506e215df5996b82e.wav

    Поиск ограничен каталогом farfield.
    """

    normalized_path = audio_filepath.replace("\\", "/")
    relative_path = Path(normalized_path)

    base_directory = FARFIELD_DIR.resolve()

    candidates = []

    if relative_path.is_absolute():
        candidates.append(relative_path)
    else:
        candidates.extend([
            FARFIELD_DIR / relative_path,
            FARFIELD_DIR.parent / relative_path,
            ASR_TEST_DIR / relative_path,
        ])

    # Дополнительная попытка поиска по имени файла.
    candidates.append(
        FARFIELD_DIR / relative_path.name
    )

    checked = set()

    for candidate in candidates:
        try:
            resolved = candidate.resolve()

            if resolved in checked:
                continue

            checked.add(resolved)

            # Не допускаем случайного чтения файлов из crowd.
            resolved.relative_to(base_directory)

            if resolved.is_file():
                return resolved

        except (ValueError, OSError):
            continue

    return None


def load_manifest():
    """
    Читает manifest.jsonl и проверяет наличие аудиофайлов.
    """

    if not MANIFEST_FILE.is_file():
        raise FileNotFoundError(
            f"Не найден манифест: {MANIFEST_FILE}"
        )

    dataset = []
    missing_files = []

    with open(
        MANIFEST_FILE,
        "r",
        encoding="utf-8"
    ) as file:

        for line_number, line in enumerate(file, start=1):

            if not line.strip():
                continue

            try:
                entry = json.loads(line)

            except json.JSONDecodeError as error:
                raise ValueError(
                    f"Ошибка JSON в строке {line_number}: {error}"
                )

            required_fields = [
                "audio_filepath",
                "text",
            ]

            for field in required_fields:
                if field not in entry:
                    raise ValueError(
                        f"В строке {line_number} отсутствует поле {field}"
                    )

            audio_path = resolve_audio_path(
                entry["audio_filepath"]
            )

            if audio_path is None:
                missing_files.append(
                    entry["audio_filepath"]
                )
                continue

            reference = entry["text"].strip()

            if not reference:
                continue

            dataset.append({
                "id": entry.get("id", ""),
                "audio_filepath": entry["audio_filepath"],
                "audio_path": audio_path,
                "reference": reference,
                "duration": float(entry.get("duration", 0)),
            })

    if missing_files:
        examples = "\n".join(missing_files[:10])

        raise FileNotFoundError(
            f"Не найдены аудиофайлы: {len(missing_files)}\n"
            f"Первые отсутствующие файлы:\n{examples}\n"
            "Проверь, что содержимое test.tar распаковано "
            "в каталог audio/farfield."
        )

    if not dataset:
        raise ValueError("В Farfield не найдено аудиозаписей.")

    return dataset


# ============================================================
# ЧТЕНИЕ И ПОДГОТОВКА АУДИО
# ============================================================

def read_audio(audio_path):
    """
    Читает WAV, преобразует его в mono и float32.
    При необходимости изменяет частоту дискретизации на 16 кГц.
    """

    samples, sample_rate = sf.read(
        str(audio_path),
        dtype="float32",
        always_2d=True,
    )

    # Stereo -> mono.
    if samples.shape[1] > 1:
        samples = np.mean(
            samples,
            axis=1,
            dtype=np.float32,
        )
    else:
        samples = samples[:, 0]

    if sample_rate != SAMPLE_RATE:
        divisor = gcd(sample_rate, SAMPLE_RATE)

        up = SAMPLE_RATE // divisor
        down = sample_rate // divisor

        samples = resample_poly(
            samples,
            up,
            down,
        ).astype(np.float32)

    return samples, SAMPLE_RATE


# ============================================================
# СОЗДАНИЕ РАСПОЗНАВАТЕЛЯ
# ============================================================

def create_recognizer(model_name, model_directory):
    """
    Создаёт OfflineRecognizer на базе Transducer.
    """

    files = get_model_files(model_directory)

    if files is None:
        raise FileNotFoundError(
            f"Не удалось найти все файлы модели: {model_directory}"
        )

    print(f"\nЗагрузка модели: {model_name}")
    print(f"Каталог: {model_directory}")

    print(f"Encoder: {files['encoder'].name}")
    print(f"Decoder: {files['decoder'].name}")
    print(f"Joiner:  {files['joiner'].name}")

    recognizer = sherpa_onnx.OfflineRecognizer.from_transducer(
        encoder=str(files["encoder"]),
        decoder=str(files["decoder"]),
        joiner=str(files["joiner"]),
        tokens=str(files["tokens"]),
        num_threads=2,
        sample_rate=SAMPLE_RATE,
        decoding_method="greedy_search",
        provider="cpu",
    )

    return recognizer


# ============================================================
# РАСПОЗНАВАНИЕ
# ============================================================

def recognize(recognizer, audio_path):
    """
    Распознаёт один WAV-файл.
    """

    samples, sample_rate = read_audio(audio_path)

    stream = recognizer.create_stream()

    stream.accept_waveform(
        sample_rate,
        samples,
    )

    recognizer.decode_stream(stream)

    return stream.result.text


# ============================================================
# НОРМАЛИЗАЦИЯ ТЕКСТА
# ============================================================

def normalize_text(text):
    """
    Нормализация перед расчётом WER и CER.

    - нижний регистр;
    - ё заменяется на е;
    - пунктуация удаляется;
    - повторяющиеся пробелы сокращаются.
    """

    text = text.lower()

    text = text.replace("ё", "е")

    text = re.sub(
        r"[^\w\s]",
        " ",
        text,
    )

    text = re.sub(
        r"\s+",
        " ",
        text,
    ).strip()

    return text


# ============================================================
# СОХРАНЕНИЕ РЕЗУЛЬТАТОВ
# ============================================================

def save_predictions(dataset):
    """
    Сохраняет эталонные тексты и результаты обеих моделей.
    """

    ASR_TEST_DIR.mkdir(
        parents=True,
        exist_ok=True,
    )

    fieldnames = [
        "id",
        "audio_filepath",
        "duration",
        "reference",
        "small_zipformer",
        "large_zipformer",
    ]

    with open(
        PREDICTIONS_FILE,
        "w",
        encoding="utf-8-sig",
        newline="",
    ) as file:

        writer = csv.DictWriter(
            file,
            fieldnames=fieldnames,
        )

        writer.writeheader()

        for item in dataset:
            writer.writerow({
                "id": item["id"],
                "audio_filepath": item["audio_filepath"],
                "duration": item["duration"],
                "reference": item["reference"],
                "small_zipformer": item.get(
                    "small_zipformer", ""
                ),
                "large_zipformer": item.get(
                    "large_zipformer", ""
                ),
            })


# ============================================================
# ЗАПУСК ОДНОЙ МОДЕЛИ
# ============================================================

def evaluate_model(
    model_name,
    model_directory,
    dataset,
    output_column,
    checkpoint_every,
):
    """
    Запускает модель на всём наборе данных.
    Периодически сохраняет промежуточные результаты.
    """

    load_start = time.perf_counter()

    recognizer = create_recognizer(
        model_name,
        model_directory,
    )

    load_time = time.perf_counter() - load_start

    inference_time = 0.0

    print(f"\nНачало распознавания: {model_name}")
    print(f"Записей: {len(dataset)}")

    for index, item in enumerate(dataset, start=1):

        start = time.perf_counter()

        try:
            prediction = recognize(
                recognizer,
                item["audio_path"],
            )

        except Exception as error:
            save_predictions(dataset)

            raise RuntimeError(
                f"Ошибка распознавания файла "
                f"{item['audio_filepath']}: {error}"
            ) from error

        elapsed = time.perf_counter() - start

        inference_time += elapsed

        item[output_column] = prediction

        if (
            index % checkpoint_every == 0
            or index == len(dataset)
        ):
            save_predictions(dataset)

            print(
                f"[{model_name}] "
                f"{index}/{len(dataset)} "
                f"| обработано: {index / len(dataset) * 100:.1f}% "
                f"| время: {inference_time:.1f} сек."
            )

    del recognizer
    gc.collect()

    return {
        "load_time": load_time,
        "inference_time": inference_time,
    }


# ============================================================
# РАСЧЁТ WER И CER
# ============================================================

def calculate_metrics(references, predictions):
    """
    Вычисляет общие WER и CER по всему набору данных.

    Метрики рассчитываются по суммарному числу ошибок,
    а не как среднее арифметическое процентов отдельных фраз.
    """

    normalized_references = [
        normalize_text(text)
        for text in references
    ]

    normalized_predictions = [
        normalize_text(text)
        for text in predictions
    ]

    wer_value = jiwer.wer(
        normalized_references,
        normalized_predictions,
    )

    cer_value = jiwer.cer(
        normalized_references,
        normalized_predictions,
    )

    return wer_value * 100, cer_value * 100


# ============================================================
# СОХРАНЕНИЕ СВОДНОЙ ТАБЛИЦЫ
# ============================================================

def save_metrics(metrics):
    """
    Сохраняет сводные показатели в CSV.
    """

    fields = [
        "model",
        "WER_percent",
        "CER_percent",
        "audio_count",
        "audio_duration_sec",
        "model_load_sec",
        "inference_sec",
        "RTF",
    ]

    with open(
        METRICS_FILE,
        "w",
        encoding="utf-8-sig",
        newline="",
    ) as file:

        writer = csv.DictWriter(
            file,
            fieldnames=fields,
        )

        writer.writeheader()
        writer.writerows(metrics)


# ============================================================
# MAIN
# ============================================================

def main():
    parser = argparse.ArgumentParser(
        description="Оценка русских ASR-моделей на GOLOS Farfield."
    )

    parser.add_argument(
        "--limit",
        type=int,
        default=0,
        help="Количество записей для теста. 0 — весь датасет.",
    )

    parser.add_argument(
        "--threads",
        type=int,
        default=2,
        help="Количество потоков для распознавания.",
    )

    parser.add_argument(
        "--checkpoint-every",
        type=int,
        default=100,
        help="Частота сохранения промежуточных результатов.",
    )

    args = parser.parse_args()

    if args.threads < 1:
        raise ValueError("--threads должен быть не меньше 1.")

    if args.checkpoint_every < 1:
        raise ValueError("--checkpoint-every должен быть не меньше 1.")

    # Загрузка Farfield.
    print("Загрузка манифеста GOLOS Farfield...")

    dataset = load_manifest()

    print(f"Найдено записей: {len(dataset)}")

    if args.limit > 0:
        dataset = dataset[:args.limit]

        print(
            f"Ограничение теста: {len(dataset)} записей."
        )

    audio_duration = sum(
        item["duration"]
        for item in dataset
    )

    print(
        f"Общая длительность аудио: "
        f"{audio_duration / 60:.2f} мин."
    )

    # Поиск большой модели.
    large_model_directory = find_large_model()

    if get_model_files(SMALL_MODEL_DIR) is None:
        raise FileNotFoundError(
            f"Не найдены файлы маленькой модели: {SMALL_MODEL_DIR}"
        )

    print("\nМаленькая модель:", SMALL_MODEL_DIR)
    print("Большая модель:", large_model_directory)

    # Порядок запуска: сначала выбранная модель,
    # затем модель для сравнения.
    model_configurations = [
        (
            "Small Zipformer RU",
            SMALL_MODEL_DIR,
            "small_zipformer",
        ),
        (
            "Large Zipformer RU",
            large_model_directory,
            "large_zipformer",
        ),
    ]

    timings = {}

    for model_name, model_directory, output_column in model_configurations:

        timings[output_column] = evaluate_model(
            model_name=model_name,
            model_directory=model_directory,
            dataset=dataset,
            output_column=output_column,
            checkpoint_every=args.checkpoint_every,
        )

    # Расчёт итоговых метрик.
    references = [
        item["reference"]
        for item in dataset
    ]

    small_predictions = [
        item["small_zipformer"]
        for item in dataset
    ]

    large_predictions = [
        item["large_zipformer"]
        for item in dataset
    ]

    small_wer, small_cer = calculate_metrics(
        references,
        small_predictions,
    )

    large_wer, large_cer = calculate_metrics(
        references,
        large_predictions,
    )

    # Формирование сводной таблицы.
    metrics = []

    for (
        model_name,
        column,
        wer_value,
        cer_value,
    ) in [
        (
            "Small Zipformer RU",
            "small_zipformer",
            small_wer,
            small_cer,
        ),
        (
            "Large Zipformer RU",
            "large_zipformer",
            large_wer,
            large_cer,
        ),
    ]:
        timing = timings[column]

        rtf = (
            timing["inference_time"] / audio_duration
            if audio_duration > 0
            else 0
        )

        metrics.append({
            "model": model_name,
            "WER_percent": round(wer_value, 2),
            "CER_percent": round(cer_value, 2),
            "audio_count": len(dataset),
            "audio_duration_sec": round(audio_duration, 2),
            "model_load_sec": round(timing["load_time"], 2),
            "inference_sec": round(timing["inference_time"], 2),
            "RTF": round(rtf, 4),
        })

    save_predictions(dataset)
    save_metrics(metrics)

    # Вывод результатов.
    print("\n")
    print("=" * 65)
    print("ИТОГОВЫЕ РЕЗУЛЬТАТЫ")
    print("=" * 65)

    print(
        f"{'Модель':<25}"
        f"{'WER':>12}"
        f"{'CER':>12}"
        f"{'RTF':>12}"
    )

    print("-" * 65)

    for result in metrics:
        print(
            f"{result['model']:<25}"
            f"{result['WER_percent']:>11.2f}%"
            f"{result['CER_percent']:>11.2f}%"
            f"{result['RTF']:>12.4f}"
        )

    print("-" * 65)

    print(f"Количество записей: {len(dataset)}")
    print(f"Длительность аудио: {audio_duration / 60:.2f} мин.")

    print(
        f"\nРезультаты распознавания: {PREDICTIONS_FILE}"
    )

    print(
        f"Сводные метрики: {METRICS_FILE}"
    )


if __name__ == "__main__":
    main()