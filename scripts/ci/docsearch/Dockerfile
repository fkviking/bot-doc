FROM alpine:3@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e AS source
WORKDIR /app
# Algolia DocSearch v1.6.0
ADD --checksum=sha256:10527ca815db12e2e39dbf5542f0d529351ea6e6e8a254ad4715b1e139ed3da4 https://codeload.github.com/algolia/docsearch-scraper/tar.gz/c55479e1c196c12703157338c531451b4f859def /tmp/scraper.tar.gz
RUN apk add --no-cache patch
RUN tar -xzf /tmp/scraper.tar.gz --strip-components=1 && mv scraper/src .
COPY scrapy.patch .
RUN patch -p1 < scrapy.patch

FROM python:3.11-slim-bookworm@sha256:239247b4474bd06f64928957080b8b3f0e6b889288c1d1c9cbe77ad489628254
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY --from=source /app/LICENSE .
COPY --from=source /app/src ./src
ENV PYTHONUNBUFFERED=1
USER nobody
ENTRYPOINT ["python", "-m", "src.index"]
