FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt ./
RUN pip install --no-cache-dir --only-binary :all: -r requirements.txt
COPY *.py ./
ENV PORT=4300
EXPOSE 4300
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "4300"]
