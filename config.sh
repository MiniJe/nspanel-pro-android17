# Loads config.env (your own values; never committed) for the scripts in this
# repository. Sourced by them, not run. See config.example.env.
_cfg="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/config.env"
if [ ! -f "$_cfg" ]; then
	echo "config.env is missing: copy config.example.env to config.env and fill it in" >&2
	exit 1
fi
# tr: a file saved by a Windows editor has CR at the end of every line
. <(tr -d '\r' <"$_cfg")
unset _cfg
: "${NSPANEL_SERIAL:?NSPANEL_SERIAL is empty in config.env}"
