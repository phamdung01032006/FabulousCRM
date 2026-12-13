#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region EventHandlers

// Kiểm tra tên nguồn khách hàng không trống và không trùng (LS01).
//
Procedure BeforeWrite(Cancel)

	If DataExchange.Load Then
		Return;
	EndIf;

	NormalizedName = TrimAll(Description);
	If Not ValueIsFilled(NormalizedName) Then
		ShowFieldError("Description", "Vui lòng nhập tên nguồn khách hàng.");
		Cancel = True;
		Return;
	EndIf;

	Description = NormalizedName;

	Query = New Query;
	Query.Text =
	"SELECT TOP 1
	|	Sources.Ref AS Ref
	|FROM
	|	Catalog.LeadSources AS Sources
	|WHERE
	|	Sources.Description = &Description
	|	AND Sources.Ref <> &CurrentRef
	|	AND NOT Sources.DeletionMark";
	Query.SetParameter("Description", NormalizedName);
	Query.SetParameter("CurrentRef", Ref);

	Selection = Query.Execute().Select();
	If Selection.Next() Then
		ShowFieldError("Description", StrTemplate("Nguồn khách hàng '%1' đã tồn tại.", NormalizedName));
		Cancel = True;
	EndIf;

EndProcedure

#EndRegion

#Region Private

Procedure ShowFieldError(FieldName, Text)

	Message = New UserMessage;
	Message.Text = Text;
	Message.Field = FieldName;
	Message.SetData(ThisObject);
	Message.Message();

EndProcedure

#EndRegion

#EndIf
