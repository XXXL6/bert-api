import requests

url = "http://127.0.0.1:8000/predict"
data = {
    "text": "The system will allow users to collaborate and share information securely with 80% of users finding the support beneficial."
}

res = requests.post(url, json=data)
print(res.json())
