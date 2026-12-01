FROM docker.io/node:24-bookworm-slim AS web-builder
WORKDIR /web
COPY cmd/sshpiperd-webadmin/internal/httpapi/web/package.json cmd/sshpiperd-webadmin/internal/httpapi/web/package-lock.json ./
RUN npm ci
COPY cmd/sshpiperd-webadmin/internal/httpapi/web/ ./
RUN npm run build


FROM docker.io/golang:1.26-bookworm AS builder
ARG VER=devel
ARG BUILDTAGS
ARG EXTERNAL=0
ENV CGO_ENABLED=0
WORKDIR /src

# Kaniko does not reliably support BuildKit RUN --mount or Dockerfile heredocs.
COPY . .
COPY --from=web-builder /web/dist ./cmd/sshpiperd-webadmin/internal/httpapi/web/dist

RUN mkdir -p /sshpiperd/plugins \
 && if [ "${EXTERNAL}" = "1" ]; then \
      cp sshpiperd /sshpiperd; \
      cp -r plugins /sshpiperd; \
      if [ -f sshpiperd-webadmin ]; then cp sshpiperd-webadmin /sshpiperd; fi; \
      if [ -f sshpiperd-admin ]; then cp sshpiperd-admin /sshpiperd; fi; \
    else \
      go build -o /sshpiperd -ldflags "-X main.mainver=${VER}" ./cmd/...; \
      go build -o /sshpiperd/plugins -tags "${BUILDTAGS}" ./plugin/... ./e2e/testplugin/...; \
    fi


FROM builder AS testrunner
COPY --from=farmer1992/openssh-static:V_9_8_P1 /usr/bin/ssh /usr/bin/ssh-9.8p1
COPY --from=farmer1992/openssh-static:V_8_0_P1 /usr/bin/ssh /usr/bin/ssh-8.0p1


FROM docker.io/busybox AS sshpiperd
ARG USERID=1000
ARG GROUPID=1000
RUN addgroup -S -g "${GROUPID}" sshpiperd \
 && adduser -S -u "${USERID}" -G sshpiperd sshpiperd \
 && mkdir /etc/ssh/ \
 && chown -R "${USERID}:${GROUPID}" /etc/ssh/
COPY --from=builder --chown=${USERID} /sshpiperd/ /sshpiperd

# Runtime setup:
ENV SSHPIPERD_SERVER_KEY_GENERATE_MODE=notexist PLUGIN=workingdir
ENTRYPOINT ["/sshpiperd/sshpiperd"]

USER ${USERID}:${GROUPID}
EXPOSE 2222
