# app/main.py
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from typing import List, Dict, Any
import torch
import torch.nn.functional as F

# from transformers import AutoTokenizer, AutoModelForSequenceClassification
from transformers import DistilBertTokenizer, DistilBertForSequenceClassification
from fastapi.middleware.cors import CORSMiddleware

MODEL_DIR = "distilbert_model"  # 改成你的模型路径
DEVICE = "cuda" if torch.cuda.is_available() else "cpu"
device = torch.device("cuda" if torch.cuda.is_available() else "cpu")

app = FastAPI(title="BERT Classifier API")


app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],  # 允许所有域名访问，开发调试用
    allow_credentials=True,
    allow_methods=["*"],  # 允许所有 HTTP 方法（GET, POST 等）
    allow_headers=["*"],  # 允许所有请求头
)


class PredictRequest(BaseModel):
    text: str


class PredictResponse(BaseModel):
    label: str
    label_id: int
    confidence: float
    all_probs: Dict[str, float]


# 用 app.state 存模型或其他全局变量
@app.on_event("startup")
def load_model():
    # 这段在服务启动时运行一次，避免每个请求重复加载
    tokenizer = DistilBertTokenizer.from_pretrained(MODEL_DIR)
    model = DistilBertForSequenceClassification.from_pretrained(MODEL_DIR)
    model.to(device)
    model.eval()
    # 标签映射（根据你训练时的映射）
    import joblib

    label_encoder = joblib.load("label_encoder.pkl")

    # classes_ 是一个 numpy 数组，按索引就是类别 id
    label_map = {i: label for i, label in enumerate(label_encoder.classes_)}
    # label_map = {0: "neg", 1: "pos"}  # 根据实际替换
    app.state.tokenizer = tokenizer
    app.state.model = model
    app.state.label_map = label_map


@app.post("/predict", response_model=PredictResponse)
def predict(req: PredictRequest):
    text = req.text
    tokenizer = app.state.tokenizer
    model = app.state.model
    label_map = app.state.label_map

    # 编码
    inputs = tokenizer(text, return_tensors="pt", truncation=True, padding=True)
    inputs = {k: v.to(DEVICE) for k, v in inputs.items()}

    # 推理（禁梯度，并用 model.eval）
    with torch.no_grad():
        outputs = model(**inputs)
        logits = outputs.logits  # shape (1, num_labels)
        probs = F.softmax(logits, dim=-1).cpu().numpy()[0]  # 转成 numpy 数组

    # 取最大类
    best_id = int(probs.argmax())
    confidence = float(probs[best_id])
    all_probs = {label_map[i]: float(probs[i]) for i in range(len(probs))}
    return PredictResponse(
        label=label_map[best_id],
        label_id=best_id,
        confidence=confidence,
        all_probs=all_probs,
    )


# 健康检查
@app.get("/ping")
def ping():
    return {"status": "ok"}
