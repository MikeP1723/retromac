# The Linux build-and-test image for RetromacCore: Swift plus the archive tools a desktop Linux has.
FROM swift:latest
RUN apt-get update \
 && apt-get install -y --no-install-recommends libarchive-tools unzip xz-utils 7zip \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --create-home --uid 1000 dev || true \
 && mkdir -p /build && chown 1000:1000 /build
# Not root: several tests check that unwritable places are refused.
USER 1000
ENV HOME=/tmp/home
