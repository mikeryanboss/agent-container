FROM ${templateOption:baseImage}

# The container user gets the host user's name and home directory (passed in by
# devcontainer.json), so paths in the host's ~/.claude and ~/.gemini and in the
# project are the same inside and outside the container. updateRemoteUserUID then
# gives it the host user's UID.
ARG USERNAME=dev
ARG USER_HOME=/home/dev
RUN (userdel -r ubuntu 2>/dev/null || true) \
    && useradd --create-home --home-dir "${USER_HOME}" --shell /bin/bash "${USERNAME}"

# Project tools: add the packages and installers this project needs below.
# RUN apt-get update \
#     && apt-get install -y --no-install-recommends <packages> \
#     && rm -rf /var/lib/apt/lists/*
