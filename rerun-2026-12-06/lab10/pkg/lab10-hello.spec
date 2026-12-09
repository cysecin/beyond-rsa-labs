Name:           %{?pkgname}%{!?pkgname:lab10-hello}
Version:        1.0
Release:        1
Summary:        Lab 10 test package (one small text file)
License:        MIT
BuildArch:      noarch
%description
Lab 10 test package: one small text file, used only to test package signatures.
%install
mkdir -p %{buildroot}/usr/share/lab10
echo "hello from lab 10" > %{buildroot}/usr/share/lab10/%{name}.txt
%files
/usr/share/lab10/%{name}.txt
