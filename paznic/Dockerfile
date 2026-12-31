# Paznicul panoului: adb + mosquitto_pub + un script.
FROM alpine:3.22
RUN apk add --no-cache android-tools mosquitto-clients bash coreutils jq tzdata iproute2
COPY paznic.sh /paznic.sh
CMD ["bash", "/paznic.sh"]
