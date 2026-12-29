/* SPDX-License-Identifier: CC0-1.0
 * Parse the conditional sequences without selecting a profile or opening a card.
 */
#define _POSIX_C_SOURCE 200809L
#include <alsa/asoundlib.h>
#include <stdlib.h>
#include <string.h>

static snd_config_t *lookup(snd_config_t *root, const char *path)
{
	snd_config_t *node;
	if (snd_config_search(root, path, &node) < 0) {
		fprintf(stderr, "Missing speaker setting: %s\n", path);
		exit(1);
	}
	return node;
}

static const char *text(snd_config_t *root, const char *path)
{
	const char *value;
	if (snd_config_get_string(lookup(root, path), &value) < 0) {
		fprintf(stderr, "Expected string at %s\n", path);
		exit(1);
	}
	return value;
}

static void expect(snd_config_t *root, const char *path, const char *expected)
{
	const char *actual = text(root, path);
	if (strcmp(actual, expected)) {
		fprintf(stderr, "%s: expected %s, got %s\n", path, expected, actual);
		exit(1);
	}
}

int main(void)
{
	snd_input_t *in;
	snd_config_t *root;
	if (snd_input_stdio_open(&in, "ucm/Speaker.conf", "r") < 0 ||
	    snd_config_top(&root) < 0 || snd_config_load(root, in) < 0)
		return 1;
	snd_input_close(in);
	snd_config_t *speaker = lookup(root, "SectionDevice.Speaker");
	expect(speaker, "Value.PlaybackPCM", "hw:${CardId},2");
	const char *controls[] = {
		"name='Left Spk Switch'", "name='Left Spk2 Switch'",
		"name='Right Spk Switch'", "name='Right Spk2 Switch'"
	};
	snd_config_t *conditions = lookup(speaker, "If");
	if (snd_config_get_type(conditions) != SND_CONFIG_TYPE_COMPOUND)
		return 1;
	snd_config_iterator_t pos, next;
	snd_config_for_each(pos, next, conditions) {
		snd_config_t *gate = snd_config_iterator_entry(pos);
		expect(gate, "Condition.Type", "ControlExists");
		const char *control = text(gate, "Condition.Control");
		size_t i = 0;
		while (i < 4 && (!controls[i] || strcmp(controls[i], control)))
			i++;
		if (i == 4) {
			fprintf(stderr, "Unexpected or duplicate gate: %s\n", control);
			return 1;
		}
		controls[i] = NULL;
		char command[64];
		snprintf(command, sizeof(command), "%s on", control);
		expect(gate, "True.EnableSequence.0", "cset");
		expect(gate, "True.EnableSequence.1", command);
		snprintf(command, sizeof(command), "%s off", control);
		expect(gate, "True.DisableSequence.0", "cset");
		expect(gate, "True.DisableSequence.1", command);
	}
	snd_config_delete(root);
	for (size_t i = 0; i < 4; i++) {
		if (controls[i]) {
			fprintf(stderr, "Missing gate: %s\n", controls[i]);
			return 1;
		}
	}
	puts("PASS: PCM 2 and all four guarded speaker on/off pairs");
}
