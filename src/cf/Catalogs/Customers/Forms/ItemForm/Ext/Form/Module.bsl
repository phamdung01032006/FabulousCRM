&AtClient
Procedure PhoneOnChange(Item)
	WarningText = FindDuplicateCustomerAtServer(Object.Phone, Object.Ref);
	If ValueIsFilled(WarningText) Then
		ShowMessageBox(Undefined, WarningText);
	EndIf;
EndProcedure

&AtServerNoContext
Function FindDuplicateCustomerAtServer(RawPhone, CurrentRef)
	Normalized = TrimAll(String(RawPhone));
	Normalized = StrReplace(Normalized, " ", "");
	Normalized = StrReplace(Normalized, "-", "");
	Normalized = StrReplace(Normalized, ".", "");
	If Not ValueIsFilled(Normalized) Then
		Return "";
	EndIf;
	Query = New Query;
	Query.Text =
	"SELECT TOP 1
	|	Customers.Code AS Code,
	|	Customers.Description AS Description
	|FROM
	|	Catalog.Customers AS Customers
	|WHERE
	|	Customers.Phone = &Phone
	|	AND Customers.Ref <> &CurrentRef
	|	AND NOT Customers.DeletionMark";
	Query.SetParameter("Phone", Normalized);
	Query.SetParameter("CurrentRef", CurrentRef);
	Selection = Query.Execute().Select();
	If Selection.Next() Then
		Return StrTemplate("Cảnh báo: SĐT %1 đã tồn tại ở khách %2 (%3).",
			Normalized, Selection.Description, Selection.Code);
	EndIf;
	Return "";
EndFunction

&AtClient
Procedure CreateDemand(Command)
	If Not ValueIsFilled(Object.Ref) Then
		ShowMessageBox(Undefined, "Vui lòng lưu hồ sơ khách hàng trước khi tạo nhu cầu.");
		Return;
	EndIf;
	OpenForm("Catalog.PurchaseDemands.ObjectForm", New Structure("Basis", Object.Ref));
EndProcedure