# Sifos PowerShell PSA Arbitrary location installer
#
# version updated 06-12-23
#
# Removed the check for bwidget from this version, as that package is now
# installed in ~config from Sifos_PSA_Archive_5_x_xx.tar.
#
# This version contains additional error information to inform the user if
# they are attempting to install to a directory that they are not allowed
# to write to (higher probability if they attempt to use the default
# target /usr/local), with a suggestion to use the -t arg.
#
# This script contains statements that use the 'expr' command, which exists
# on various versions of Linux, but does not exist on BSD Unix platforms.
# This installer will work in Dash shells, which is the shell that is run
# by /bin/sh in newer versions of Debian.

ScriptVersion="5.03.01 06-12-2023"

DisplayHelp () {
  echo "Script: ${0}"
  echo ""
  echo "Version ${ScriptVersion}"
  echo ""
  echo "Usage:"
  echo ""
  echo "  if you run the script with no arguments, the default"
  echo "  installation directory will be /usr/local/Sifos, and"
  echo "  the default personal directory will be $HOME."
  echo ""
  echo "  An alternative target installation directory and or"
  echo "  a 'home' directory may be specified on the command line:"
  echo ""
  echo "   -t target_directory"
  echo ""
  echo "      Specifies the location for the runtime library files."
  echo "      The directory MUST exist before running this script."
  echo "      The director 'Sifos' will be created below this directory."
  echo ""
  echo "   -p home_directory"
  echo ""
  echo "      Specifies the location for config, contrib, and results"
  echo "      files. User modifiable runtime config files are also"
  echo "      copied to this location. The directory MUST exist before"
  echo "      running this script. The directories 'bin' and 'Sifos'"
  echo "      will be created below this directory."
  echo ""
  echo "  NOTE: you MUST have write permission in both directories."
  echo ""
}

nonStandardTgt=NO
nonStandardHome=NO

case $# in
	0) tgtDir=/usr/local
	    homeDir=$HOME ;;
	1) DisplayHelp
	    exit 1 ;;
	2) tgtDir=UNDEFINED
	    homeDir=UNDEFINED
	    if [ "$1" = "-t" ]
	    then
	      tgtDir=${2}
	      nonStandardTgt=YES
	      homeDir=$HOME
	    fi
	    if [ "$1" = "-p" ]
	    then
	      homeDir=${2}
	      nonStandardHome=YES
	      tgtDir=/usr/local
	    fi ;;
	4) tgtDir=UNDEFINED
	    homeDir=UNDEFINED
	    if [ "${1}" = "-t" ]
	    then
	      tgtDir=${2}
	      nonStandardTgt=YES
	    fi
	    if [ "${1}" = "-p" ]
	    then
	      homeDir=${2}
	      nonStandardHome=YES
	    fi
	    if [ "${3}" = "-t" ]
	    then
	      tgtDir=${4}
	      nonStandardTgt=YES
	    fi
	    if [ "${3}" = "-p" ]
	    then
	      homeDir=${4}
	      nonStandardHome=YES
	    fi ;;
esac

if [ "${tgtDir}" = "UNDEFINED" ]
then
  echo ""
  echo "Invalid command line arguments"
  echo ""
  DisplayHelp
  exit 1
fi

if [ "${homeDir}" = "UNDEFINED" ]
then
  echo ""
  echo "Invalid command line arguments"
  echo ""
  DisplayHelp
  exit 1
fi

# Check to see if the user terminated either of the paths with '/'

# Note: some platforms do not support the string arguments such as
#       length with the "expr" command. At this point, the only
#       implementation that has been discovered with this limitation
#       is "expr" on a macOS. A "pure" shell script method is
#       supported (as of the time this comment was added, sh in
#       O/S version 10.11 (El Capitan).
#
#       Supporting both methods is necessary because the 'pure'
#       shell script method will not work in all environments, It
#       will work in Bourne, Bash, and other shells that are
#       supersets of Bourne. There is one specific statement:
#       ( ${var:index} ) that will not work in the default 'sh'
#       found in newer Debian distros, which is a shell named Dash.
#       Those distros do include a version of the "expr" command
#       that does support the string related arguments.

# Bash and sh has been discovered to have the environment variable
# OSTYPE available on many Linux and BSD platforms, but on
# newer Debian platforms, sh (Dash) does not contain this variable
# in the environment.
len=${#OSTYPE}
if [ "$len" -gt 0 ]
then
  osTyp=${OSTYPE}
else
  osTyp="UNKNOWN"
fi

if echo "$osTyp" | grep -q "darw"; then

  # The expr string args are NOT supported in this shell. Try the
  # shell only method (there does not appear to be any rigourous
  # technique that can be used to determine at runtime exactly
  # which shell this script is running in...).

  # get the number of characters in the string
  lastCharIndex=${#tgtDir}
  # perform the math operation to change this to the index of the last char
  lastCharIdx=$(($lastCharIndex-1))
  # extract the last char
  lastChar="${tgtDir:$lastCharIdx}"

  if [ "${lastChar}" = "/" ]
  then
    echo "detected '/' at end of target directory path - correcting"
    tgtDir=${tgtDir:0:$lastCharIdx}
  fi

  lastCharIndex=${#homeDir}
  lastCharIdx=$(($lastCharIndex-1))
  lastChar=${homeDir:$lastCharIdx}

  if [ "${lastChar}" = "/" ]
  then
    echo "Detected '/' at end of home directory path - correcting"
    homeDir=${homeDir:0:$lastCharIdx}
  fi

else

  # The expr command is supported in this shell. 

  lastCharIndex=`expr length ${tgtDir}`
  lastChar=`expr substr ${tgtDir} ${lastCharIndex} 1`

  if [ "${lastChar}" = "/" ]
  then
    echo "detected '/' at end of target directory path - correcting"
    desiredStrLen=`expr ${lastCharIndex} - 1`
    tgtDir=`expr substr ${tgtDir} 1 ${desiredStrLen}`
  fi
   
  lastCharIndex=`expr length ${homeDir}`
  lastChar=`expr substr ${homeDir} ${lastCharIndex} 1`
   
  if [ "${lastChar}" = "/" ]
  then
    echo "detected '/' at end of home directory path - correcting"
    desiredStrLen=`expr ${lastCharIndex} - 1`
    homeDir=`expr substr ${homeDir} 1 ${desiredStrLen}`
  fi

fi

echo ""
echo "***********************************************************************"
echo ""
echo "Sifos PowerShell PSA Linux Installer Version ${ScriptVersion}"
echo ""
echo "Target installation directory: ${tgtDir}"
echo "           Personal directory: ${homeDir}"
echo ""
echo "Proceed with installation? (Y or N)"
read resp

if [ "${resp}" = "Y" ]
then
  echo "Starting installation"
  echo ""
  echo "***********************************************************************"
else
  echo "Aborting installation at user request."
  echo ""
  echo "***********************************************************************"
  exit 1
fi

# Ok, we now know where the files are supposed to go. Test to see
# if the root directories exist, and verify that we can create the
# target directories and open up the permissions.

pathPredicate=${tgtDir%/*}
baseNm=${tgtDir##*/}

if test -e ${tgtDir}
then
  echo "located ${tgtDir}, checking for ${tgtDir}/Sifos"
  if test -e ${tgtDir}/Sifos
  then
    echo "located ${tgtDir}/Sifos"
  else
    if mkdir ${tgtDir}/Sifos
    then
      echo "created ${tgtDir}/Sifos"
    else
      echo "Could not create ${tgtDir}/Sifos"
      echo ""
      echo "*********************************************************************"
      if [ osTyp="UNKNOWN" ]
      then
        osTyp=$(uname -s)
      fi
      echo "WARNING: ${tgtDir} is not writable on this host, os: ${osTyp}."
      echo "         Re-run the installer, and specify a different target"
      echo "         directory using the -t argument. Use arg help to see"
      echo "         all of the command line arguments."
      echo "*********************************************************************"
      echo ""
      echo "Aborting installation."
      echo ""
      exit 1
    fi
  fi
else
  echo "The target path ${tgtDir} does not exist. You must create it"
  echo "before running this installer."
  echo ""
  echo "Aborting installation."
  echo ""
  exit 1
fi

if chmod 777 ${tgtDir}/Sifos
then
  echo "set permissions on ${tgtDir}/Sifos to rwxrwxrwx"
else
  echo "could not set permissions on ${tgtDir}/Sifos"
  echo ""
  echo "Aborting installation."
  echo ""
  exit 1
fi

if test -e ${tgtDir}/Sifos/PSA3000
then
  echo "WARNING: located pre-existing directory ${tgtDir}/Sifos/PSA3000"
  echo ""
  echo "This directory will be deleted and replaced during this installation."
  echo ""
  echo "Do you want to continue the installation? (Y or N)"
  read resp

  if [ "${resp}" = "Y" ]
  then
    if rm -r -f ${tgtDir}/Sifos/PSA3000
    then
      echo "Successfully deleted pre-existing ${tgtDir}/Sifos/PSA3000"
    else
      echo "Unable to delete pre-existing ${tgtDir}/Sifos/PSA3000"
      echo ""
      echo "Aborting installation."
      echo ""
      exit 1
    fi
  else
    echo "Aborting installation at user request."
    exit 1
  fi
fi

if test -e ${homeDir}
then
  echo "located ${homeDir}"

  if test -e ${homeDir}/bin
  then
    echo "located ${homeDir}/bin"
  else
    if mkdir ${homeDir}/bin
    then
      echo "created ${homeDir}/bin"
    else
      echo "Could not create ${homeDir}/bin"
      echo ""
      echo "Aborting installation."
      echo ""
      exit 1
    fi
  fi

  if test -e ${homeDir}/Sifos
  then
    echo "located ${homeDir}/Sifos"
  else
    if mkdir ${homeDir}/Sifos
    then
      echo "created ${homeDir}/Sifos"
    else
      echo "Could not create ${homeDir}/Sifos"
      echo ""
      echo "Aborting installation."
      echo ""
      exit 1
    fi
  fi

  if test -e ${homeDir}/Sifos/PSA3000
  then
    echo "located ${homeDir}/Sifos/PSA3000"
  else
    if mkdir ${homeDir}/Sifos/PSA3000
    then
      echo "created ${homeDir}/Sifos/PSA3000"
    else
      echo "Could not create ${homeDir}/Sifos/PSA3000"
      echo ""
      echo "Aborting installation."
      echo ""
      exit 1
    fi
  fi

else
  echo "The 'home' path ${homeDir} does not exist. You must create it"
  echo "before running this installer."
  echo ""
  echo "Aborting installation."
  echo ""
  exit 1
fi

if chmod 0777 ${homeDir}/bin
then
  echo "set permissions on ${homeDir}/bin to rwxrwxrwx"
else
  echo "could not set permissions on ${homeDir}/bin"
  echo ""
  echo "Aborting installation."
  echo ""
  exit 1
fi

if chmod -R 0777 ${homeDir}/Sifos
then
  echo "set permissions on ${homeDir}/Sifos to rwxrwxrwx"
else
  echo "could not set permissions on ${homeDir}/Sifos"
  echo ""
  echo "Aborting installation."
  echo ""
  exit 1
fi

# Since both target locations exist, and we were able to create the
# subdirectories under homeDir, we are ready to proceed.

numFiles=$(ls Sifos_PSA_Archive_5*.tar | wc -l)

if [ "${numFiles}" -gt 1 ]
then
  echo ""
  echo "PROBLEM"
  echo ""
  echo "Found more than one Sifos_PSA_Archive_5*.tar under the current"
  echo "directory.  You MUST remove all older files, and leave only"
  echo "the file that you want to install from."
  echo ""
  echo "Aborting installation."
  echo ""
  exit 1
fi

if test -e Sifos_PSA_Archive_5*.tar
then
  echo "Sifos PSA tar located"
else
  echo "Cannot located the Sifos PSA tar install file!"
  echo ""
  echo "Aborting installation."
  echo ""
  exit 1
fi

echo "Deleting any pre-existing Sifos v5 PSA tar files from ${tgtDir}/Sifos."
rm -f ${tgtDir}/Sifos/Sifos_PSA_Archive_5*.tar
rm -f ${tgtDir}/Sifos/Sifos_PSA_2P_CTS_5*.tar
rm -f ${tgtDir}/Sifos/Sifos_PSA_4P_CTS_5*.tar

echo "Copying Sifos PSA tar file to ${tgtDir}/Sifos"
cp Sifos_PSA_Archive_5*.tar ${tgtDir}/Sifos

# Check to see if either the 2P or 4P CTS tarballs exist. If they do,
# they also need to be copied to the target directory.
#
# The fileset publishing scheme has been extended to separate the CTS 
# containers from the rest of the PowerShell PSA fileset. The Linux
# archives that the CTS containers will be published in are:
#
#    Sifos_PSA_2P_CTS_5*.tar
#    Sifos_PSA_4P_CTS_5*.tar
#
# The user will be able to download these files from the 2P or 4P
# CTS Keycode pages on the Sifos website (accessible to users with a
# valid tracking service).

numFiles=$(ls Sifos_PSA_2P_CTS_5*.tar | wc -l)

if [ "${numFiles}" -gt 1 ]
then
  echo ""
  echo "PROBLEM"
  echo ""
  echo "Found more than one Sifos_PSA_2P_CTS_5*.tar under the current"
  echo "directory.  You MUST remove all older files, and leave only"
  echo "the file that you want to install from."
  echo ""
  echo "Aborting installation."
  echo ""
  exit 1
fi

if test -e Sifos_PSA_2P_CTS_5*.tar
then
  echo "Sifos PSA 2P CTS tar located, copying to ${tgtDir}/Sifos"
  cp Sifos_PSA_2P_CTS_5*.tar ${tgtDir}/Sifos
else
  echo "No Sifos PSA 2P CTS tar located."
fi

numFiles=$(ls Sifos_PSA_4P_CTS_5*.tar | wc -l)

if [ "${numFiles}" -gt 1 ]
then
  echo ""
  echo "PROBLEM"
  echo ""
  echo "Found more than one Sifos_PSA_4P_CTS_5*.tar under the current"
  echo "directory.  You MUST remove all older files, and leave only"
  echo "the file that you want to install from."
  echo ""
  echo "Aborting installation."
  echo ""
  exit 1
fi

if test -e Sifos_PSA_4P_CTS_5*.tar
then
  echo "Sifos PSA 4P CTS tar located, copying to ${tgtDir}/Sifos"
  cp Sifos_PSA_4P_CTS_5*.tar ${tgtDir}/Sifos
else
  echo "No Sifos PSA 4P CTS tar located."
fi

echo "Changing directory to ${tgtDir}/Sifos"
cd ${tgtDir}/Sifos

echo "Unpacking the Sifos PSA tar file."

tar -xvf Sifos_PSA_Archive_5*.tar

# If either the 2P or 4P CTS tarballs exist, unpack them as well.

if test -e Sifos_PSA_2P_CTS_5*.tar
then
  echo "Unpacking the Sifos PSA 2P CTS tar file."
  tar -xvf Sifos_PSA_2P_CTS_5*.tar
fi

if test -e Sifos_PSA_4P_CTS_5*.tar
then
  echo "Unpacking the Sifos PSA 4P CTS tar file."
  tar -xvf Sifos_PSA_4P_CTS_5*.tar
fi

# Now copy various files to the specified homeDir

echo "Copying rc files to ${homeDir}/Sifos/PSA3000"

echo "tclshrc.tcl"
cp -f PSA3000/tclshrc.tcl ${homeDir}/Sifos/PSA3000/tclshrc.tcl
echo "tclshrc_psapi.tcl"
cp -f PSA3000/tclshrc_psapi.tcl ${homeDir}/Sifos/PSA3000/tclshrc_psapi.tcl
echo "tclshrcAPI_LIB.tcl"
cp -f PSA3000/tclshrcAPI_LIB.tcl ${homeDir}/Sifos/PSA3000/tclshrcAPI_LIB.tcl
echo "wishrc.tcl"
cp -f PSA3000/wishrc.tcl ${homeDir}/Sifos/PSA3000/wishrc.tcl
echo "wishrc_psapi.tcl"
cp -f PSA3000/wishrc_psapi.tcl ${homeDir}/Sifos/PSA3000/wishrc_psapi.tcl
echo "PSAIrc.tcl"
cp -f PSA3000/PSA_Interactive/PSAIrc.tcl ${homeDir}/Sifos/PSA3000/PSAIrc.tcl
echo "PVAIrc.tcl"
cp -f PSA3000/PVA_Interactive/PVAIrc.tcl ${homeDir}/Sifos/PSA3000/PVAIrc.tcl

# Copy the PowerShell & PSA Interactive shell scripts to the $HOME/bin directory
echo "Copying launcher scripts to ${homeDir}/bin"
echo "PowerShell_TCL_5.sh"
cp -f PSA3000/PowerShell_TCL_5.sh ${homeDir}/bin/PowerShell_TCL_5.sh
echo "PowerShell_WISH_5.sh"
cp -f PSA3000/PowerShell_WISH_5.sh ${homeDir}/bin/PowerShell_WISH_5.sh
echo "PSA_Interactive_5.sh"
cp -f PSA3000/PSA_Interactive/PSA_Interactive_5.sh ${homeDir}/bin/PSA_Interactive_5.sh
echo "PVA_Interactive_5.sh"
cp -f PSA3000/PVA_Interactive/PVA_Interactive_5.sh ${homeDir}/bin/PVA_Interactive_5.sh

echo "Copying de-installer script to ${homeDir}/bin"
cp -f PSA3000/psa_deinstaller_5.sh ${homeDir}/bin/psa_deinstaller_5.sh

echo "Copying ~Config to ${homeDir}/Sifos/PSA3000"
cp -R PSA3000/Config ${homeDir}/Sifos/PSA3000
echo "Copying ~Contrib to ${homeDir}/Sifos/PSA3000"
cp -R PSA3000/Contrib ${homeDir}/Sifos/PSA3000
echo "Copying ~Results to ${homeDir}/Sifos/PSA3000"
cp -R PSA3000/Results ${homeDir}/Sifos/PSA3000
echo "Copying ~Emul to ${homeDir}/Sifos/PSA3000"
cp -R PSA3000/Emul ${homeDir}/Sifos/PSA3000
echo "Copying ~documentation to ${homeDir}/Sifos/PSA3000"
cp -R PSA3000/documentation ${homeDir}/Sifos/PSA3000

if [ "${homeDir}" = "${tgtDir}" ]
then
  echo "Removing directories from target directory and home directory are the same."
  echo "Inhibiting directory removal."
else
  # Remove these directories from the installation target
  echo "Removing directories from ${tgtDir}/Sifos/PSA3000"
  echo "Config"
  rm -f -r PSA3000/Config
  echo "Contrib"
  rm -f -r PSA/Contrib
  echo "Emul"
  rm -f -r PSA3000/Emul
  echo "Results"
  rm -f -r PSA3000/Results
  echo "documentation"
  rm -f -r PSA3000/documentation
fi

# Set Read-Write-Execute Permissions in User Home Directories
echo "setting permissions on ${homeDir}/Sifos/PSA3000 to rwxrwxrwx"
chmod -R 0777 ${homeDir}/Sifos/PSA3000

# Set Execute Permissions in shell script directory
echo "setting permissions on ${homeDir}/bin scripts to r-xr-xr-x"
chmod 0555 ${homeDir}/bin/*.sh

# Check to see if this is a 64-bit machine
archType=`arch`

if [ "${archType}" = "x86_64" ]
then
  echo ""
  echo "Installation is being performed on a $archType machine."
  if test -e /usr/lib64
  then
    echo "Copying libplpa.so.0 to /usr/lib64"
    cp -f PSA3000/PSA_Interactive/sifos_lib/libplpa.so.0 /usr/lib64
    if test -e /usr/lib64/libplpa.so.0
    then
      echo "Succeeded!"
    else
      echo "Failed!"
    fi
  else
    echo "Did not located /usr/lib64.  You will need to copy the file:"
    echo " "
    echo "  ${tgtDir}/PSA3000/PSA_Interactive/sifos_lib/libplpa.so.0"
    echo " "
    echo "to the runtime library directory."
    echo " "
    echo "NOTE: this copy can be skipped if you are not running the"
    echo "       Conformance Test Suite."
  fi
fi

echo "Installation is complete."
echo ""
echo "See the file Sifos_Linux_Running_readme for information regarding"
echo "how to run PowerShell PSA applications."

if [ "${nonStandardTgt}" = "YES" ]
then
  echo ""
  echo "NOTE: you have specified a non-standard target installation directory."
  echo ""
  echo "      You MUST define the environment variable SIFOS_PSA50_ROOT."
  echo "      For example, add the following statement to $HOME/.bashrc:"
  echo ""
  echo "         export SIFOS_PSA50_ROOT=${tgtDir}/Sifos/PSA3000"
  echo ""
fi

if [ "${nonStandardHome}" = "YES" ]
then
  echo ""
  echo "NOTE: you have specified a non-standard target 'home' directory."
  echo ""
  echo "      You MUST define the environment variable SIFOS_PSA50_HOME."
  echo "      For example, add the following statement to $HOME/.bashrc:"
  echo ""
  echo "         export SIFOS_PSA50_HOME=${homeDir}/Sifos/PSA3000"
  echo ""
fi

