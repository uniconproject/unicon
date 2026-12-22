/*
 * raudio.r - the system's own volume controls, for VAttrib().
 *
 * Sounds are played by src/common/uaudio.c.
 */
#ifdef Audio

void MixUnInitialize();
int MixInitialize();
int LinuxMixer(char * cmd);

/*
 *  audio mixer
 *      Windows 32: Based on Windows Multimedia -lwinmm
 *      Linux     : Based on the OSS APIs
 *  Author      : Ziad Al-Sharif, zsharif@cs.uidaho.edu
 *  Date        : April 1, 2006
 */

int AudioMixer(char * cmd)
{
   int res;
#if NT
   res = WinMixer(cmd);
#else
   res = LinuxMixer(cmd);
#endif
   MixUnInitialize();
   return res;
}

/* Linux mixer based on the OSS system  */
#if !NT && !defined(HAVE_LINUX_SOUNDCARD_H)
/*
 * No OSS mixer on this platform (e.g. macOS): the mixer cannot be opened,
 * so mixer attributes fail.
 */
int OpenMixer() { return -1; }
int CloseMixer() { return 0; }
int LinuxMixer(char * cmd) { return -1; }
#endif                                  /* !NT && !HAVE_LINUX_SOUNDCARD_H */

#if !NT && defined(HAVE_LINUX_SOUNDCARD_H)

/* names of available mixer devices */
const char *sound_device_names[] = SOUND_DEVICE_NAMES;

/* file descriptor for mixer device */
int mixer_fd;

/* bit masks of mixer information */
int recsrc, devmask, recmask,stereodevs, caps;

int OpenMixer();
int CloseMixer();
int SetMixerAttribute(char * dev, int value);
int GetMixerAttribute(char * dev);
int PrintAllMixerAttribute(char *device);


int OpenMixer()
{

   /* open mixer, read only */
   mixer_fd = open("/dev/mixer", O_RDONLY);
   if (mixer_fd == -1) {
      /* unable to open /dev/mixer */
      return mixer_fd;
      }

   /* get needed information about the mixer */
   if ( ioctl(mixer_fd, SOUND_MIXER_READ_DEVMASK, &devmask) == -1 )
      return -1; /* ioctl failed */

   if ( ioctl(mixer_fd, SOUND_MIXER_READ_STEREODEVS, &stereodevs) == -1)
      return -1; /* ioctl failed */

   /* get all of the information about the mixer */
   if ( ioctl(mixer_fd, SOUND_MIXER_READ_RECSRC, &recsrc) == -1)
      return -1; /* ioctl failed */

   if ( ioctl(mixer_fd, SOUND_MIXER_READ_RECMASK, &recmask) == -1)
      return -1; /* ioctl failed */

   if ( ioctl(mixer_fd, SOUND_MIXER_READ_CAPS, &caps) == -1)
      return -1; /* ioctl failed */

   return mixer_fd;
}

int CloseMixer()
{
   close(mixer_fd);
   return 0;
}

int SetMixerAttribute(char *dev, int value)
{
   int left, right, level;      /* gain settings */
   int device;          /* which mixer device to set */
   int i;                       /* general purpose loop counter */

   /* figure out which device to use */
   for (i = 0 ; i < SOUND_MIXER_NRDEVICES ; i++)
      if (((1 << i) & devmask) && !strcmp(dev, sound_device_names[i]))
         break;
   if (i == SOUND_MIXER_NRDEVICES) {    /* didn't find a match */
      /* "dev" is not a valid mixer device */
      return -1;
      }

   /* we have a valid mixer device */
   device = i;

   left = right = value;

   /* issue warning if left and right gains given for non-stereo device */
   if ((left != right) && !((1 << i) & stereodevs)) {
      /* Warning: "dev" is not a stereo device  */
      }

   /* encode both channels into one value */
   level = (right << 8) + left;

   /* set gain */
   if (ioctl(mixer_fd, MIXER_WRITE(device), &level) == -1) {
      return -1; /* MIXER_WRITE ioctl failed */
      }

   /* unpack left and right levels returned by sound driver */
   left  = level & 0xff;
   right = (level & 0xff00) >> 8;

   level = (left + right) / 2;
   return level;
}

int GetMixerAttribute(char * dev)
{
   int left, right, level;   /* gain settings */
   int device;               /* which mixer device to set */
   int i;                    /* general purpose loop counter */

   /* figure out which device to use */
   for (i = 0 ; i < SOUND_MIXER_NRDEVICES ; i++)
      if (((1 << i) & devmask) && !strcmp(dev, sound_device_names[i]))
         break;
   if (i == SOUND_MIXER_NRDEVICES) {
      /* didn't find a match             */
      /* dev is not a valid mixer device */
      return -1;
      }

   device = i;

   if ((1 << i) & stereodevs) {
      if (ioctl(mixer_fd, MIXER_READ(device), &level) == -1)
         return -1; /* ioctl failed */
      left  = level & 0xff;
      right = (level & 0xff00) >> 8;
      level = (left + right) / 2;
      }
   else { /* only one channel */
      if (ioctl(mixer_fd, MIXER_READ(device), &level) == -1)
         return -1; /* ioctl failed */
      level = level & 0xff;
      }
   return level;
}

int LinuxMixer(char * cmd) /* cmd: eg. "vol=50" */
{
   int i = 0;
   char val[5] = {'\0'};
   int  cmdiVal = -1;
   char cmdsVal[10] = {'\0'};
   char *strptr = NULL, *p = NULL;

   if (MixInitialize() >= 0) {
      /*----------------parse cmd; */
      p = strchr(cmd,'=');
      if (p != NULL) { /* cmd: "cmd=ival" */
         strptr = cmd;
         while (strptr != p) {
            if (i >= (int)sizeof(cmdsVal) - 1)
               return -1;               /* no such channel */
            cmdsVal[i++] = *strptr++;
            }
         cmdsVal[i] = '\0';
         for (i = 0; *++p != '\0' && i < (int)sizeof(val) - 1; )
            val[i++] = *p;
         val[i] = '\0';
         cmdiVal = atoi(val);
         }
      else {  /* cmd: "cmd" */
         if (strlen(cmd) >= sizeof(cmdsVal))
            return -1;
         strcpy(cmdsVal, cmd);
         }

      /*----------------*/
      if ( !strcmp(cmdsVal,"wave"))
         strcpy(cmdsVal,"pcm");

      /*----------------*/
      if (cmdiVal > -1){
         if ( !strcmp(cmdsVal,"mic")){
            SetMixerAttribute(cmdsVal, cmdiVal);
            return SetMixerAttribute("igain", cmdiVal);
            }
         else
            if ( !strcmp(cmdsVal,"phone")){
               SetMixerAttribute("phin", cmdiVal);  /* phin:  is phone  */
               /* phout: is Master Mono */
               return SetMixerAttribute("phout", cmdiVal);
               }
            else
               return SetMixerAttribute(cmdsVal, cmdiVal);
         }
      else {
         if (!strcmp(cmdsVal,"mic")){
            GetMixerAttribute(cmdsVal);
            return GetMixerAttribute("igain");
            }
         if (!strcmp(cmdsVal,"phone")){
            GetMixerAttribute("phin");   /* phin:  is phone  */
            return GetMixerAttribute("phout");  /* phout: is Master Mono */
            }
         else
            return GetMixerAttribute(cmdsVal);
         }
      }
   return -1;
}
#endif /* if !NT && HAVE_LINUX_SOUNDCARD_H */

/*    Win 32 Mixer: based on the Windows Multimedia and -lwinmm library    */
#if NT

unsigned int mixid;
HMIXER       hmix;
int  opened=0;
int  loaded=0;
int  numlines=0;
MIXERLINE * mxl_List[256]={NULL};
int VolumeDevmask[256];
int MuteDevmask[256];
#define mxfactr 655.35

/*void print_NameValue(int device);*/
void Clear();
int OpenMixer();
int CloseMixer();
void print_AllMixerLinesInfo();
int GetAllMixerLinesInfo();
int GetAllMixerLinesVolume();
int GetMixerLineVolume(unsigned int i);
int SetAllMixerLinesVolume(DWORD Volume);
int SetMixerLineVolume(unsigned int i, DWORD Volume);
int GetAllMixerLinesMuteState();
int GetMixerLineMuteState(unsigned int i);
int SetMixerLineMuteState(unsigned int i, LONG Val);

void Clear()
{
   int i;
   for (i=0; i< numlines; ++i) {
      if(mxl_List[i] != NULL)
         free(mxl_List[i]);
      VolumeDevmask[numlines] = -1;
      MuteDevmask[numlines]   = -1;
      }
   numlines=0;
}

int OpenMixer()
{
   int i;
   MMRESULT res;
   if (opened)
      return -1;
   res = mixerOpen(&hmix,0,0,0,MIXER_OBJECTF_MIXER | CALLBACK_WINDOW);
   if( res != MMSYSERR_NOERROR)
      return -1;
   res = mixerGetID((HMIXEROBJ)hmix,&mixid,MIXER_OBJECTF_HMIXER);
   if(res != MMSYSERR_NOERROR)
      return -1;
   opened = 1;
   loaded = 0;
   return 1;
}

int CloseMixer()
{
   if (hmix != NULL)
      if(mixerClose(hmix) == MMSYSERR_NOERROR){
         hmix = NULL;
         Clear();
         return 1;
         }
   return -1;
}

/*
 * gets all the mxl info and store them in mxl_List[],
 * numlines: is the number of the available mixer lines
 */
int GetAllMixerLinesInfo()
{
   unsigned int i,k,num;
   MIXERLINE    *pmxl;
   MMRESULT     res;
   MIXERCAPS   mxcaps;
   numlines=0;
   if (!opened)
      return -1;
   res = mixerGetDevCaps(mixid, &mxcaps, sizeof(MIXERCAPS));
   if(res != MMSYSERR_NOERROR)
      return -1;
   for (i = 0 ; i < mxcaps.cDestinations ; i++){
      pmxl= (MIXERLINE*)malloc(sizeof(MIXERLINE));
      if (pmxl == NULL)  return -1;
      pmxl->cbStruct = sizeof(MIXERLINE);
      pmxl->dwDestination = i;
      res = mixerGetLineInfo((HMIXEROBJ)hmix, pmxl,
                             MIXER_GETLINEINFOF_DESTINATION);
      if (res == MMSYSERR_NOERROR){
         num = pmxl->cConnections;
         /*---*/
         mxl_List[numlines]=pmxl;
         VolumeDevmask[numlines]= -1;
         MuteDevmask[numlines]  = -1;
         numlines++;
         /*---*/
         for (k = 0 ; k < num ; k++){
            pmxl= (MIXERLINE*)malloc(sizeof(MIXERLINE));
            if (pmxl == NULL)  return -1;
            pmxl->cbStruct = sizeof(MIXERLINE);
            pmxl->dwDestination = i;
            pmxl->dwSource = k;
            res = mixerGetLineInfo((HMIXEROBJ)hmix, pmxl,
                                   MIXER_GETLINEINFOF_SOURCE);
            if (res == MMSYSERR_NOERROR){
               /*---*/
               mxl_List[numlines]=pmxl;
               VolumeDevmask[numlines]= -1;
               MuteDevmask[numlines]  = -1;
               numlines++;
               /*---*/
               }
            else free(pmxl);
            }
         } else free(pmxl);
      }
   loaded = 1;
   return 1;
}

int GetAllMixerLinesVolume()
{
   unsigned int i;
   MMRESULT     res;
   MIXERCAPS   mxcaps;
   MIXERCONTROL        mxc;
   MIXERLINECONTROLS   mxlc;
   MIXERCONTROLDETAILS mxcd;
   MIXERCONTROLDETAILS_UNSIGNED mxcdVolume;
   DWORD dwVal=0;

   if (!opened)
      return -1;
   res = mixerGetDevCaps(mixid,&mxcaps,sizeof(MIXERCAPS));
   if(res != MMSYSERR_NOERROR)
      return -1;

   for (i = 0 ; i < numlines ; i++){
      /* get dwControlID */
      mxlc.cbStruct = sizeof(MIXERLINECONTROLS);
      mxlc.dwLineID = mxl_List[i]->dwLineID;/*mxl.dwLineID;*/
      mxlc.dwControlType = MIXERCONTROL_CONTROLTYPE_VOLUME;
      mxlc.cControls = 1;
      mxlc.cbmxctrl = sizeof(MIXERCONTROL);
      mxlc.pamxctrl = &mxc;
      res = mixerGetLineControls((HMIXEROBJ)hmix, &mxlc,
                     MIXER_OBJECTF_HMIXER | MIXER_GETLINECONTROLSF_ONEBYTYPE);
      if ( res != MMSYSERR_NOERROR){
         VolumeDevmask[i] = -1;
         }
      else {
         mxcd.cbStruct = sizeof(MIXERCONTROLDETAILS);
         mxcd.dwControlID = mxc.dwControlID;
         mxcd.cChannels = 1;
         mxcd.cMultipleItems = 0;
         mxcd.cbDetails = sizeof(MIXERCONTROLDETAILS_UNSIGNED);
         mxcd.paDetails = &mxcdVolume;
         res = mixerGetControlDetails((HMIXEROBJ)hmix,&mxcd,
                       MIXER_OBJECTF_HMIXER | MIXER_GETCONTROLDETAILSF_VALUE);
         if( res != MMSYSERR_NOERROR){
            VolumeDevmask[i] = -1;
            }
         else {
            dwVal = mxcdVolume.dwValue;
            VolumeDevmask[i] = dwVal;
            }
         }
      }
   loaded = 1;
   return dwVal;
}

int GetMixerLineVolume(unsigned int i)
{
   MMRESULT     res;
   MIXERCAPS   mxcaps;
   MIXERCONTROL        mxc;
   MIXERLINECONTROLS   mxlc;
   MIXERCONTROLDETAILS mxcd;
   MIXERCONTROLDETAILS_UNSIGNED mxcdVolume;
   DWORD dwVal=0;

   if (!opened)
      return -1;
   /*   res = mixerGetDevCaps(mixid,&mxcaps,sizeof(MIXERCAPS)); */
   /*   if(res != MMSYSERR_NOERROR) */
   /*           return -1; */

   /* get dwControlID */
   mxlc.cbStruct = sizeof(MIXERLINECONTROLS);
   mxlc.dwLineID = mxl_List[i]->dwLineID;/*mxl.dwLineID; */
   mxlc.dwControlType = MIXERCONTROL_CONTROLTYPE_VOLUME;
   mxlc.cControls = 1;
   mxlc.cbmxctrl = sizeof(MIXERCONTROL);
   mxlc.pamxctrl = &mxc;
   res = mixerGetLineControls((HMIXEROBJ)hmix,&mxlc,
                    MIXER_OBJECTF_HMIXER | MIXER_GETLINECONTROLSF_ONEBYTYPE);
   if ( res != MMSYSERR_NOERROR){
      VolumeDevmask[i] = -1;
      }
   else {
      mxcd.cbStruct = sizeof(MIXERCONTROLDETAILS);
      mxcd.dwControlID = mxc.dwControlID;
      mxcd.cChannels = 1;
      mxcd.cMultipleItems = 0;
      mxcd.cbDetails = sizeof(MIXERCONTROLDETAILS_UNSIGNED);
      mxcd.paDetails = &mxcdVolume;
      res = mixerGetControlDetails((HMIXEROBJ)hmix,&mxcd,MIXER_OBJECTF_HMIXER |
                                   MIXER_GETCONTROLDETAILSF_VALUE);
      if (res != MMSYSERR_NOERROR){
         VolumeDevmask[i] = -1;
         }
      else {
         dwVal = mxcdVolume.dwValue;
         VolumeDevmask[i] = dwVal;
         }
      }
   loaded = 1;
   return dwVal;
}

int SetAllMixerLinesVolume(DWORD Volume)
{
   unsigned int i;
   MMRESULT     res;
   MIXERCAPS   mxcaps;
   MIXERCONTROL        mxc;
   MIXERLINECONTROLS   mxlc;
   MIXERCONTROLDETAILS mxcd;
   MIXERCONTROLDETAILS_UNSIGNED mxcdVolume = {(DWORD)(Volume * mxfactr)};
   DWORD dwVal=0;

   if (!opened)
      return -1;
   res = mixerGetDevCaps(mixid,&mxcaps,sizeof(MIXERCAPS));
   if(res != MMSYSERR_NOERROR)
      return -1;

   for (i = 0 ; i < numlines ; i++){
      /* get dwControlID */
      mxlc.cbStruct = sizeof(MIXERLINECONTROLS);
      mxlc.dwLineID = mxl_List[i]->dwLineID;/*mxl.dwLineID;*/
      mxlc.dwControlType = MIXERCONTROL_CONTROLTYPE_VOLUME;
      mxlc.cControls = 1;
      mxlc.cbmxctrl = sizeof(MIXERCONTROL);
      mxlc.pamxctrl = &mxc;
      res = mixerGetLineControls((HMIXEROBJ)hmix,&mxlc,MIXER_OBJECTF_HMIXER |
                                 MIXER_GETLINECONTROLSF_ONEBYTYPE);
      if ( res != MMSYSERR_NOERROR){
         VolumeDevmask[i] = -1;
         }
      else {
         mxcd.cbStruct = sizeof(MIXERCONTROLDETAILS);
         mxcd.dwControlID = mxc.dwControlID;
         mxcd.cChannels = 1;
         mxcd.cMultipleItems = 0;
         mxcd.cbDetails = sizeof(MIXERCONTROLDETAILS_UNSIGNED);
         mxcd.paDetails = &mxcdVolume;
         res = mixerSetControlDetails((HMIXEROBJ)hmix,&mxcd,
                      MIXER_OBJECTF_HMIXER | MIXER_GETCONTROLDETAILSF_VALUE);
         if (res != MMSYSERR_NOERROR) {
            VolumeDevmask[i] = -1;
            }
         else {
            dwVal = mxcdVolume.dwValue;
            VolumeDevmask[i] = dwVal;
            }
         }
      }
   loaded = 1;
   return dwVal;
}

int SetMixerLineVolume(unsigned int i, DWORD Volume)
{
   MMRESULT res;
   MIXERCAPS   mxcaps;
   MIXERCONTROL        mxc;
   MIXERLINECONTROLS   mxlc;
   MIXERCONTROLDETAILS mxcd;
   MIXERCONTROLDETAILS_UNSIGNED mxcdVolume = { (DWORD)(Volume * mxfactr) };
   DWORD dwVal=0;

   if (!opened)
      return -1;
   res = mixerGetDevCaps(mixid,&mxcaps,sizeof(MIXERCAPS));
   if(res != MMSYSERR_NOERROR)
      return -1;

   /* get dwControlID */
   mxlc.cbStruct = sizeof(MIXERLINECONTROLS);
   mxlc.dwLineID = mxl_List[i]->dwLineID;/*mxl.dwLineID;*/

   mxlc.dwControlType = MIXERCONTROL_CONTROLTYPE_VOLUME;
   mxlc.cControls = 1;
   mxlc.cbmxctrl = sizeof(MIXERCONTROL);
   mxlc.pamxctrl = &mxc;
   res = mixerGetLineControls((HMIXEROBJ)hmix,&mxlc,
                    MIXER_OBJECTF_HMIXER | MIXER_GETLINECONTROLSF_ONEBYTYPE);
   if (res != MMSYSERR_NOERROR) {
      VolumeDevmask[i] = -1;
      }
   else {
      mxcd.cbStruct = sizeof(MIXERCONTROLDETAILS);
      mxcd.dwControlID = mxc.dwControlID;
      mxcd.cChannels = 1;
      mxcd.cMultipleItems = 0;
      mxcd.cbDetails = sizeof(MIXERCONTROLDETAILS_UNSIGNED);
      mxcd.paDetails = &mxcdVolume;
      res = mixerSetControlDetails((HMIXEROBJ)hmix,&mxcd,MIXER_OBJECTF_HMIXER |
                                   MIXER_GETCONTROLDETAILSF_VALUE);
      if (res != MMSYSERR_NOERROR) {
         VolumeDevmask[i] = -1;
         }
      else {
         dwVal = mxcdVolume.dwValue;
         VolumeDevmask[i] = dwVal;
         }
      }
   loaded = 1;
   return dwVal;
}

int GetAllMixerLinesMuteState()
{
   unsigned int i;
   MMRESULT     res;
   MIXERCAPS   mxcaps;
   MIXERCONTROL        mxc;
   MIXERLINECONTROLS   mxlc;
   MIXERCONTROLDETAILS mxcd;
   MIXERCONTROLDETAILS_BOOLEAN mxcdMute;    /*new*/
   DWORD dwVal=0;

   if (!opened)
      return -1;
   res = mixerGetDevCaps(mixid,&mxcaps,sizeof(MIXERCAPS));
   if (res != MMSYSERR_NOERROR)
      return -1;

   for (i = 0 ; i < numlines ; i++){
      /* get dwControlID */
      mxlc.cbStruct = sizeof(MIXERLINECONTROLS);
      mxlc.dwLineID = mxl_List[i]->dwLineID;/*mxl.dwLineID;*/
      mxlc.dwControlType = MIXERCONTROL_CONTROLTYPE_MUTE;  /*new*/
      mxlc.cControls = 1;
      mxlc.cbmxctrl = sizeof(MIXERCONTROL);
      mxlc.pamxctrl = &mxc;
      res = mixerGetLineControls((HMIXEROBJ)hmix,&mxlc,
                     MIXER_OBJECTF_HMIXER | MIXER_GETLINECONTROLSF_ONEBYTYPE);
      if (res != MMSYSERR_NOERROR) {
         MuteDevmask[i] = -1;
         }
      else {
         mxcd.cbStruct = sizeof(MIXERCONTROLDETAILS);
         mxcd.dwControlID = mxc.dwControlID;
         mxcd.cChannels = 1;
         mxcd.cMultipleItems = 0;
         mxcd.cbDetails = sizeof(MIXERCONTROLDETAILS_BOOLEAN); /* new */
         mxcd.paDetails = &mxcdMute;
         res = mixerGetControlDetails((HMIXEROBJ)hmix,&mxcd,
                       MIXER_OBJECTF_HMIXER | MIXER_GETCONTROLDETAILSF_VALUE);
         if (res != MMSYSERR_NOERROR) {
            MuteDevmask[i] = -1;
            }
         else {
            dwVal = mxcdMute.fValue;
            MuteDevmask[i] = dwVal;
            }
         }
      }
   loaded = 1;
   return dwVal;
}

int GetMixerLineMuteState(unsigned int i)
{
   MMRESULT     res;
   MIXERCAPS   mxcaps;
   MIXERCONTROL        mxc;
   MIXERLINECONTROLS   mxlc;
   MIXERCONTROLDETAILS mxcd;
   MIXERCONTROLDETAILS_BOOLEAN mxcdMute;    /*new*/
   DWORD dwVal=0;

   if (!opened)
      return -1;
   res = mixerGetDevCaps(mixid,&mxcaps,sizeof(MIXERCAPS));
   if(res != MMSYSERR_NOERROR)
      return -1;

   /* get dwControlID */
   mxlc.cbStruct = sizeof(MIXERLINECONTROLS);
   mxlc.dwLineID = mxl_List[i]->dwLineID;/*mxl.dwLineID;*/
   mxlc.dwControlType = MIXERCONTROL_CONTROLTYPE_MUTE;  /*new */
   mxlc.cControls = 1;
   mxlc.cbmxctrl = sizeof(MIXERCONTROL);
   mxlc.pamxctrl = &mxc;
   res = mixerGetLineControls((HMIXEROBJ)hmix,&mxlc,
                     MIXER_OBJECTF_HMIXER | MIXER_GETLINECONTROLSF_ONEBYTYPE);
   if ( res != MMSYSERR_NOERROR){
      MuteDevmask[i] = -1;
      }
   else {
      mxcd.cbStruct = sizeof(MIXERCONTROLDETAILS);
      mxcd.dwControlID = mxc.dwControlID;
      mxcd.cChannels = 1;
      mxcd.cMultipleItems = 0;
      mxcd.cbDetails = sizeof(MIXERCONTROLDETAILS_BOOLEAN); /*new */
      mxcd.paDetails = &mxcdMute;
      res = mixerGetControlDetails((HMIXEROBJ)hmix, &mxcd,
                       MIXER_OBJECTF_HMIXER | MIXER_GETCONTROLDETAILSF_VALUE);
      if (res != MMSYSERR_NOERROR) {
         MuteDevmask[i] = -1;
         }
      else {
         dwVal = mxcdMute.fValue;
         MuteDevmask[i] = dwVal;
         }
      }
   loaded = 1;
   return dwVal;
}

/* Val=[0|1], 1 means MUTE=ON, 0 means Mute=OFF  */
int SetMixerLineMuteState(unsigned int i, LONG Val)
{
   MMRESULT     res;
   MIXERCAPS   mxcaps;
   MIXERCONTROL        mxc;
   MIXERLINECONTROLS   mxlc;
   MIXERCONTROLDETAILS mxcd;
   MIXERCONTROLDETAILS_BOOLEAN mxcdMute = { Val };
   DWORD dwVal=0;

   if (!opened)
      return -1;
   res = mixerGetDevCaps(mixid,&mxcaps,sizeof(MIXERCAPS));
   if (res != MMSYSERR_NOERROR)
      return -1;

   /* get dwControlID */
   mxlc.cbStruct = sizeof(MIXERLINECONTROLS);
   mxlc.dwLineID = mxl_List[i]->dwLineID;/*mxl.dwLineID;*/
   mxlc.dwControlType = MIXERCONTROL_CONTROLTYPE_MUTE;  /*new*/
   mxlc.cControls = 1;
   mxlc.cbmxctrl = sizeof(MIXERCONTROL);
   mxlc.pamxctrl = &mxc;
   res = mixerGetLineControls((HMIXEROBJ)hmix,&mxlc,
                   MIXER_OBJECTF_HMIXER | MIXER_GETLINECONTROLSF_ONEBYTYPE);
   if (res != MMSYSERR_NOERROR) {
      MuteDevmask[i] = -1;
      }
   else {
      mxcd.cbStruct = sizeof(MIXERCONTROLDETAILS);
      mxcd.dwControlID = mxc.dwControlID;
      mxcd.cChannels = 1;
      mxcd.cMultipleItems = 0;
      mxcd.cbDetails = sizeof(MIXERCONTROLDETAILS_BOOLEAN); /* new */
      mxcd.paDetails = &mxcdMute;
      res = mixerSetControlDetails((HMIXEROBJ)hmix, &mxcd,
                       MIXER_OBJECTF_HMIXER | MIXER_GETCONTROLDETAILSF_VALUE);
      if (res != MMSYSERR_NOERROR) {
         MuteDevmask[i] = -1;
         }
      else {
         dwVal = mxcdMute.fValue;
         MuteDevmask[i] = dwVal;
         }
      }
   loaded = 1;
   return dwVal;
}

int WinMixer(char * cmd) /* cmd: eg. "vol=50" */
{
   int i = 0, k;
   char val[5] = {'\0'};
   int  cmdiVal = -1;
   char cmdsVal[10] = {'\0'};
   char *strptr= NULL, *p = NULL;
   char * DevNames[10] = {
      "Volume Contro","Wave","SW Synth","Telephone","PC Speaker",
      "CD Audio","Line In","Microphone","IIS","Phone Line"};
   char * attribs[10] = {"vol","wave","synth","telephone","speaker",
                            "cd","line","mic","iis","phoneline"};
   if (MixInitialize()) {
      /*----------------parse cmd */
      p = strchr(cmd,'=');
      if (p != NULL){ /* cmd: "cmd=ival" */
         strptr=cmd;
         while (strptr != p) {
            if (i >= (int)sizeof(cmdsVal) - 1)
               return -1;               /* no such channel */
            cmdsVal[i++] = *strptr++;
            }
         cmdsVal[i] = '\0';
         for (i = 0; *++p != '\0' && i < (int)sizeof(val) - 1; )
            val[i++] = *p;
         val[i] = '\0';
         cmdiVal = atoi(val);
         }
      else {  /* cmd: "cmd" */
         if (strlen(cmd) >= sizeof(cmdsVal))
            return -1;
         strcpy(cmdsVal, cmd);
         }

      /*----------------*/
      if( !strcmp(cmdsVal,"pcm"))
         strcpy(cmdsVal,"wave");
      if( !strcmp(cmdsVal,"phone")){
         strcpy(cmdsVal,"phoneline");
         i=9;
         }
      else
         for(i=0; i < 10; ++i)
            if(strstr(cmdsVal,attribs[i])){
               break;
               }
      if(i != 10){
         for(k=0; k < numlines; ++k){
            if (strstr(mxl_List[k]->szName,DevNames[i])) {
               if(VolumeDevmask[k] != -1)
                  if(cmdiVal > -1){
                     if(cmdiVal == 0){ /* do mute */
                        SetMixerLineMuteState((unsigned int) k,
                                              1 /*(DWORD) cmdiVal*/);
                        return (int)(SetMixerLineVolume((unsigned int) k,
                                                      (DWORD)cmdiVal)/mxfactr);
                        }
                     else { /* do unmute */
                        SetMixerLineMuteState((unsigned int) k,
                                              0 /*(DWORD) cmdiVal*/);
                        return (int)(SetMixerLineVolume((unsigned int) k,
                                                    (DWORD)cmdiVal) / mxfactr);
                        }
                     }
                  else {
                     return (int)(GetMixerLineVolume((unsigned int)k)/mxfactr);
                     }
               }
            }
         }
      }
   return -1;
}
#endif /* if NT */

int MixInitialize()
{
   if (OpenMixer() >= 0) {
#ifdef WIN32
      if (GetAllMixerLinesInfo() >= 0)
         if (GetAllMixerLinesVolume() >= 0)
            if (GetAllMixerLinesMuteState() >= 0){
               return 1;
               }
#else
      return 1;
#endif
      }
   return -1;
}

void MixUnInitialize()
{
   CloseMixer();
}
#else
/**/
#endif                                  /* Audio */
