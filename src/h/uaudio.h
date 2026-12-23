/*
 * uaudio.h - the player behind PlayAudio(), in every build with audio.
 */

/*
 * The attributes of a sound.  One that is placed is heard from the eye of
 * the 3D window with that serial number, or from 0,0,0 towards -z if it is 0.
 */
struct uaudio_sound {
   int loop;
   double volume;                       /* 0 to 1 */
   double pitch;                        /* how many times as fast it plays */
   double rate;                         /* samples a second, of a list */
   int placed;
   double at[3];
   double reach;                        /* how far off it is half as loud */
   int window;
   double eye[3], right[3];             /* of the window */
   };

/* which attribute: what uaudio_attr() returns, and uaudio_set() takes */
#define UAUDIO_LOOP     1
#define UAUDIO_VOLUME   2
#define UAUDIO_PITCH    4
#define UAUDIO_RATE     8
#define UAUDIO_AT       16
#define UAUDIO_REACH    32

/* the attributes of a sound for which none are given */
void uaudio_defaults(struct uaudio_sound *a);

/*
 * Take one attribute, "name=value", into *a.  Returns which one it is, 0 if
 * there is no such one, -1 if the value is not one for it, or -2 if it is a
 * number out of range.
 */
int uaudio_attr(const char *spec, struct uaudio_sound *a);

/*
 * Start the sound of a file, or of samples from -1 to 1, which are then
 * the player's to free().  Return a handle, which is more than 0, or 0 if
 * it cannot be played, with the reason in *why.
 */
int uaudio_play(const char *path, const struct uaudio_sound *a,
                const char **why);
int uaudio_play_samples(float *pcm, long n, const struct uaudio_sound *a,
                        const char **why);

/*
 * These return 1, or 0 if the sound is no longer playing.  uaudio_set()
 * sets the attributes in which, or returns 0 if the sound has no such ones.
 */
int uaudio_get(int handle, struct uaudio_sound *a);
int uaudio_set(int handle, const struct uaudio_sound *a, int which);
int uaudio_stop(int handle);

/* stop every sound that loops */
void uaudio_stop_loops(void);

/* the eye of window is here now, and this way, of length 1, is its right */
void uaudio_listen(int window, const double *eye, const double *right);

/* give the audio device back; the program is about to end */
void uaudio_exit(void);
